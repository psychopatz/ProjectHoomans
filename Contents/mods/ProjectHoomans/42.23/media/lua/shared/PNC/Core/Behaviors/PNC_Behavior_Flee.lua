-- Tactical Flee Behavior + Far-Migration Handoff (especially for looters and
-- defeated/spared human NPCs).
PNC = PNC or {}
PNC.BehaviorFlee = PNC.BehaviorFlee or {}

local Flee = PNC.BehaviorFlee

local DEFAULT_SAFE_DISTANCE = 55
local DEFAULT_STEP_DISTANCE = 18
local DEFAULT_MIGRATE_MIN_DIST = 350
local DEFAULT_MIGRATE_MAX_DIST = 1400
local GOAL_RECOMPUTE_MS = 2500
local STUCK_CHECK_MS = 1500
local STUCK_MIN_MOVE_SQ = 0.6 * 0.6
local ESCAPE_ANGLE_OFFSETS = { 0, 45, -45, 90, -90, 135, -135 }

local function nowMs(at)
    if at ~= nil then return tonumber(at) or 0 end
    if PNC.Core and type(PNC.Core.Now) == "function" then
        return tonumber(PNC.Core.Now()) or 0
    end
    return 0
end

local function isTileStandable(x, y, z)
    local query = PNC.TraversalQuery
    if query and type(query.GetOccupancyReason) == "function" then
        local occ = query.GetOccupancyReason(x, y, z)
        return occ ~= "solid" and occ ~= "solid_trans" and occ ~= "blocked"
    end
    local cell = getCell and getCell() or nil
    if cell and cell.getGridSquare then
        local sq = cell:getGridSquare(math.floor(x), math.floor(y), math.floor(z or 0))
        if not sq then return false end
        if sq.isFree and sq:isFree(false) == false then return false end
        return true
    end
    return true
end

local function resolveStandableFleeGoal(record, threatX, threatY, stepDist, baseAngleOffsetDeg)
    local rx = tonumber(record and record.x) or 0
    local ry = tonumber(record and record.y) or 0
    local rz = math.floor(tonumber(record and record.z) or 0)
    local tx = tonumber(threatX) or rx
    local ty = tonumber(threatY) or ry
    local dx, dy = rx - tx, ry - ty
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 0.01 then
        local seed = 0
        local idStr = tostring(record and record.id or "flee")
        for i = 1, #idStr do
            seed = (seed * 31 + string.byte(idStr, i)) % 360
        end
        local rad = math.rad(seed)
        dx, dy, len = math.cos(rad), math.sin(rad), 1
    end
    local baseAngle = math.atan2(dy, dx) + math.rad(tonumber(baseAngleOffsetDeg) or 0)
    local dist = tonumber(stepDist) or DEFAULT_STEP_DISTANCE
    local query = PNC.TraversalQuery
    local canProbe = query and type(query.FindNearestOccupable) == "function"

    for _, deg in ipairs(ESCAPE_ANGLE_OFFSETS) do
        local ang = baseAngle + math.rad(deg)
        local cx = math.floor(rx + math.cos(ang) * dist)
        local cy = math.floor(ry + math.sin(ang) * dist)
        if isTileStandable(cx, cy, rz) then
            return cx, cy
        end
        if canProbe then
            local sx, sy = query.FindNearestOccupable(cx, cy, rz, 3)
            if sx and sy then
                return math.floor(sx), math.floor(sy)
            end
        end
    end

    -- Short-range fallback (8 tiles) if far ring is surrounded by walls/fences.
    for _, deg in ipairs(ESCAPE_ANGLE_OFFSETS) do
        local ang = baseAngle + math.rad(deg)
        local cx = math.floor(rx + math.cos(ang) * 8)
        local cy = math.floor(ry + math.sin(ang) * 8)
        if isTileStandable(cx, cy, rz) then
            return cx, cy
        end
    end

    return math.floor(rx + math.cos(baseAngle) * dist), math.floor(ry + math.sin(baseAngle) * dist)
end

function Flee.ComputeFleeGoal(record, threatX, threatY, stepDist)
    return resolveStandableFleeGoal(record, threatX, threatY, stepDist, 0)
end

function Flee.StartFlee(record, opts, at)
    if type(record) ~= "table" or record.alive == false then return false, "invalid_record" end
    opts = type(opts) == "table" and opts or {}
    local now = nowMs(at)
    local tx = tonumber(opts.threatX) or tonumber(record.x) or 0
    local ty = tonumber(opts.threatY) or tonumber(record.y) or 0
    local reason = tostring(opts.reason or "morale_break")

    -- Avoid resetting flee state or re-emitting speech/rescue queries if already fleeing.
    if type(record.fleeState) == "table" and record.fleeState.active == true then
        record.fleeState.threatX = tx
        record.fleeState.threatY = ty
        return true, record.fleeState
    end

    record.activeBehavior = "flee"
    record.isHostile = false
    if type(record.runtime) == "table" then
        record.runtime.target = nil
        record.runtime.combatTarget = nil
        record.runtime.attackAction = nil
        record.runtime.inCombatUntil = 0
    end

    local gx, gy = resolveStandableFleeGoal(record, tx, ty, opts.stepDist, 0)
    record.fleeState = {
        active = true,
        reason = reason,
        threatX = tx,
        threatY = ty,
        goalX = gx,
        goalY = gy,
        goalComputedAt = now,
        lastCheckX = tonumber(record.x) or 0,
        lastCheckY = tonumber(record.y) or 0,
        lastCheckAt = now,
        escapeAngleOffset = 0,
        safeDist = tonumber(opts.safeDist) or DEFAULT_SAFE_DISTANCE,
        startedAt = now,
        migrated = false,
    }

    local Beats = PNC.Semantics and PNC.Semantics.DialogueBeats or nil
    if Beats and type(Beats.Emit) == "function" then
        local role = reason == "spared" and "flee_spared"
            or (reason == "last_standing" and "flee_last_standing" or "flee_morale_break")
        Beats.Emit("combat.flee", {
            anchor = record,
            speaker = record,
            role = role,
            poolID = "semantic.combat.flee",
        }, now)
    end
    local fleeRescue = PNC.CarryService and PNC.CarryService.FleeRescue or nil
    if fleeRescue and type(fleeRescue.ConsiderRescueForFleeingActor) == "function" then
        fleeRescue.ConsiderRescueForFleeingActor(record, {
            threatX = tx,
            threatY = ty,
            reason = reason,
            panic = opts.panic,
            stress = opts.stress,
            threatCount = opts.threatCount,
        })
    end
    return true, record.fleeState
end

function Flee.Step(record, at, zombie)
    if type(record) ~= "table" or type(record.fleeState) ~= "table" or record.fleeState.active ~= true then
        return false, "not_fleeing"
    end
    local st = record.fleeState
    local rx = tonumber(record.x) or 0
    local ry = tonumber(record.y) or 0
    local dx = rx - (tonumber(st.threatX) or rx)
    local dy = ry - (tonumber(st.threatY) or ry)
    local dist = math.sqrt(dx * dx + dy * dy)

    if dist >= (tonumber(st.safeDist) or DEFAULT_SAFE_DISTANCE) then
        st.active = false
        st.migrated = true
        local fleeRescue = PNC.CarryService and PNC.CarryService.FleeRescue or nil
        if fleeRescue and type(fleeRescue.OnCarrierReachedSafety) == "function" then
            fleeRescue.OnCarrierReachedSafety(record, "flee_safe_arrival")
        end
        -- Handoff to strengthened AbstractTraversal far-migration!
        local Traversal = PNC.AbstractTraversal
        local group = record.abstractGroupId and PNC.AbstractGroups
            and PNC.AbstractGroups.Get and PNC.AbstractGroups.Get(record.abstractGroupId) or nil
        if group and Traversal and type(Traversal.BeginFarMigration) == "function" then
            local ok, reason = Traversal.BeginFarMigration(group, {
                threatX = st.threatX,
                threatY = st.threatY,
                minDistance = DEFAULT_MIGRATE_MIN_DIST,
                maxDistance = DEFAULT_MIGRATE_MAX_DIST,
            }, at)
            return ok, ok and "far_migration_started" or reason
        end
        return true, "flee_safe_clear"
    end

    local now = nowMs(at)
    local needRecompute = (st.goalX == nil or st.goalY == nil)
        or (now - (tonumber(st.goalComputedAt) or 0) >= GOAL_RECOMPUTE_MS)
    if not needRecompute then
        local gdx = rx - st.goalX
        local gdy = ry - st.goalY
        if (gdx * gdx + gdy * gdy) <= 9.0 then
            needRecompute = true
        end
    end
    if now - (tonumber(st.lastCheckAt) or 0) >= STUCK_CHECK_MS then
        local mdx = rx - (tonumber(st.lastCheckX) or rx)
        local mdy = ry - (tonumber(st.lastCheckY) or ry)
        if (mdx * mdx + mdy * mdy) < STUCK_MIN_MOVE_SQ then
            st.escapeAngleOffset = ((tonumber(st.escapeAngleOffset) or 0) + 60) % 360
            needRecompute = true
        end
        st.lastCheckX = rx
        st.lastCheckY = ry
        st.lastCheckAt = now
    end
    if needRecompute then
        local gx, gy = resolveStandableFleeGoal(
            record,
            st.threatX,
            st.threatY,
            DEFAULT_STEP_DISTANCE,
            st.escapeAngleOffset
        )
        st.goalX, st.goalY = gx, gy
        st.goalComputedAt = now
    end
    local body = zombie or (PNC.Registry and type(PNC.Registry.GetLiveZombie) == "function"
        and PNC.Registry.GetLiveZombie(record.id)) or nil
    local common = PNC.BehaviorCommon
    if common and type(common.MoveRecord) == "function" then
        local gait = "run"
        if PNC.ActorControl and PNC.ActorControl.IsLocomotiveCarrier
            and PNC.ActorControl.IsLocomotiveCarrier(record)
        then
            gait = "walk"
        end
        common.MoveRecord(record, body, st.goalX, st.goalY, tonumber(record.z) or 0, gait, 1.5, "flee")
    end
    return true, "fleeing"
end

return Flee
