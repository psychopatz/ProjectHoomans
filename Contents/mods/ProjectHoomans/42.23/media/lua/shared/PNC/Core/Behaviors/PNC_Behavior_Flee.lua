-- Tactical Flee Behavior + Far-Migration Handoff (especially for looters and
-- defeated/spared human NPCs).
PNC = PNC or {}
PNC.BehaviorFlee = PNC.BehaviorFlee or {}

local Flee = PNC.BehaviorFlee

local DEFAULT_SAFE_DISTANCE = 40
local DEFAULT_STEP_DISTANCE = 18
local DEFAULT_MIGRATE_MIN_DIST = 350
local DEFAULT_MIGRATE_MAX_DIST = 1400
local GOAL_RECOMPUTE_MS = 2500
local STUCK_CHECK_MS = 1500
local STUCK_MIN_MOVE_SQ = 0.6 * 0.6
local STUCK_ABSTRACT_MS = 8000
local STUCK_ABSTRACT_MIN_DIST = 22
local ESCAPE_ANGLE_OFFSETS = { 0, 45, -45, 90, -90, 135, -135 }

local function isPlayerOwnedRecord(record)
    if type(record) ~= "table" then return false end
    return record.recruited == true
        or record.colonyOwned == true
        or (record.ownerUsername ~= nil and tostring(record.ownerUsername) ~= "")
        or (record.ownerOnlineID ~= nil)
        or (record.ownerPlayerKey ~= nil and tostring(record.ownerPlayerKey) ~= "")
end

local function findNearestPlayerCoords(record)
    local rx = tonumber(record and record.x)
    local ry = tonumber(record and record.y)
    if not rx or not ry then return nil, nil, nil end
    local bestX, bestY, bestDistSq = nil, nil, math.huge
    local function consider(p)
        if not p or (p.isDead and p:isDead()) then return end
        local px = p.getX and tonumber(p:getX()) or tonumber(p.x)
        local py = p.getY and tonumber(p:getY()) or tonumber(p.y)
        if not px or not py then return end
        local dx, dy = rx - px, ry - py
        local dSq = dx * dx + dy * dy
        if dSq < bestDistSq then
            bestDistSq = dSq
            bestX, bestY = px, py
        end
    end
    if PNC.Core and type(PNC.Core.ForEachPlayer) == "function" then
        PNC.Core.ForEachPlayer(consider)
    elseif type(getSpecificPlayer) == "function" then
        consider(getSpecificPlayer(0))
    end
    if bestX == nil then return nil, nil, nil end
    return bestX, bestY, math.sqrt(bestDistSq)
end

local function abstractFleeingActor(record, st, at)
    local carriedPassenger = nil
    if PNC.CarryService and type(PNC.CarryService.GetActiveByCarrier) == "function" then
        local session = PNC.CarryService.GetActiveByCarrier(record.id)
        if type(session) == "table" and session.passengerId
            and PNC.Registry and type(PNC.Registry.Get) == "function"
        then
            carriedPassenger = PNC.Registry.Get(session.passengerId)
        end
    end
    local fleeRescue = PNC.CarryService and PNC.CarryService.FleeRescue or nil
    if fleeRescue and type(fleeRescue.OnCarrierReachedSafety) == "function" then
        fleeRescue.OnCarrierReachedSafety(record, "flee_safe_arrival")
    end
    if PNC.Presence and type(PNC.Presence.Abstract) == "function" then
        if carriedPassenger and carriedPassenger.alive ~= false
            and not isPlayerOwnedRecord(carriedPassenger)
        then
            pcall(PNC.Presence.Abstract, carriedPassenger, "fled_rescued_to_abstract")
        end
        pcall(PNC.Presence.Abstract, record, "fled_to_safety")
    end
    local Traversal = PNC.AbstractTraversal
    local group = record.abstractGroupId and PNC.AbstractGroups
        and PNC.AbstractGroups.Get and PNC.AbstractGroups.Get(record.abstractGroupId) or nil
    local regroupReason = nil
    if group and Traversal and type(Traversal.BeginRendezvousRegroup) == "function" then
        local ok, reason = Traversal.BeginRendezvousRegroup(group, {
            memberId = record.id,
            passengerId = carriedPassenger and carriedPassenger.id or nil,
            memberX = record.x,
            memberY = record.y,
            memberZ = record.z,
            threatX = st.threatX,
            threatY = st.threatY,
            minDistance = DEFAULT_MIGRATE_MIN_DIST,
            maxDistance = DEFAULT_MIGRATE_MAX_DIST,
        })
        if ok then regroupReason = reason end
    elseif group and Traversal and type(Traversal.BeginFarMigration) == "function" then
        local ok = Traversal.BeginFarMigration(group, {
            threatX = st.threatX,
            threatY = st.threatY,
            minDistance = DEFAULT_MIGRATE_MIN_DIST,
            maxDistance = DEFAULT_MIGRATE_MAX_DIST,
        })
        if ok then regroupReason = "far_migration_started" end
    end
    return true, regroupReason or "flee_safe_abstracted"
end

local function nowMs(at)
    if at ~= nil then return tonumber(at) or 0 end
    if PNC.Core and type(PNC.Core.Now) == "function" then
        return tonumber(PNC.Core.Now()) or 0
    end
    return 0
end

local fleeBeatHookRegistered = false

local function ensureFleeBeatHookRegistered(Beats)
    if fleeBeatHookRegistered or type(Beats) ~= "table"
        or type(Beats.RegisterHook) ~= "function"
    then
        return
    end
    fleeBeatHookRegistered = true
    Beats.RegisterHook("combat.flee", {
        eventTypes = { "combat.flee" },
        priority = 95,
        cooldownMs = 150,
        evaluate = function(_, payload)
            if type(Beats.BuildWorldThread) ~= "function" then return nil end
            local speaker = payload and (payload.speaker or payload.anchor)
            if type(speaker) ~= "table" then return nil end
            return Beats.BuildWorldThread(speaker, payload and payload.partner or nil, {
                refPrefix = "combat_flee:" .. tostring(speaker.id or "npc"),
                family = "combat_flee",
                poolID = "semantic.combat.flee",
                eventType = "combat_flee",
                domain = "combat",
                channel = "combat",
                topic = "combat_flee",
                openAct = "WARN",
                openRole = tostring(payload.role or "flee_morale_break_open"),
                priority = 95,
                pumpImmediately = true,
                interruptAmbient = true,
                cooldowns = { ambientMs = 0, familyMs = 0, speakerMs = 0 },
                tokens = payload.tokens,
                allowInCombat = true,
                context = { topic = "combat_flee" },
            })
        end,
    })
end

local function resolveFleeRole(record, reason, opts)
    opts = type(opts) == "table" and opts or {}
    if opts.carrying == true
        or (PNC.ActorControl and type(PNC.ActorControl.IsLocomotiveCarrier) == "function"
            and PNC.ActorControl.IsLocomotiveCarrier(record) == true)
    then
        return "flee_carrying_open"
    end
    if record and record.health and record.health.state == "incapacitated" then
        return "flee_grounded_open"
    end
    if reason == "spared" then return "flee_spared_open" end
    if reason == "last_standing" then return "flee_last_standing_open" end
    if PNC.FactionTolls and type(PNC.FactionTolls.IsLooterRecord) == "function"
        and PNC.FactionTolls.IsLooterRecord(record) == true
    then
        return "flee_looter_open"
    end
    local tc = tostring(record and record.tacticalClass or "")
    if tc == "neutral" then return "flee_civilian_open" end
    return "flee_morale_break_open"
end

function Flee.EmitFleeBeat(record, role, tokens, at)
    local Beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
    if not Beats or type(Beats.Emit) ~= "function" then return false end
    ensureFleeBeatHookRegistered(Beats)
    local now = nowMs(at)
    local Perf = PNC.ConvoEngine and PNC.ConvoEngine.SpeechPerformance or nil
    if Perf and type(Perf.Interrupt) == "function" and type(record) == "table" then
        pcall(Perf.Interrupt, record, "combat_flee_override", now)
    end
    Beats.Emit("combat.flee", {
        anchor = record,
        speaker = record,
        role = tostring(role or "flee_morale_break_open"),
        poolID = "semantic.combat.flee",
        tokens = tokens,
        allowInCombat = true,
    }, now)
    return true
end

function Flee.EmitCarryingFleeBeat(carrier, passenger, at)
    local pName = "buddy"
    if passenger and PNC.ActorReference and type(PNC.ActorReference.NameFor) == "function" then
        pName = PNC.ActorReference.NameFor(carrier, passenger, {
            role = "vocative",
            unknownAddress = "buddy",
        }) or "buddy"
    elseif type(passenger) == "table" and passenger.name then
        pName = tostring(passenger.name)
    end
    return Flee.EmitFleeBeat(carrier, "flee_carrying_open", {
        ["slot.passenger.name"] = pName,
    }, at)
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

    local role = resolveFleeRole(record, reason, opts)
    Flee.EmitFleeBeat(record, role, opts.tokens, now)
    local fleeRescue = PNC.CarryService and PNC.CarryService.FleeRescue or nil
    if fleeRescue and type(fleeRescue.ConsiderRescueForFleeingActor) == "function" then
        local rescued = fleeRescue.ConsiderRescueForFleeingActor(record, {
            threatX = tx,
            threatY = ty,
            reason = reason,
            sparedRescue = opts.sparedRescue == true,
            panic = opts.panic,
            stress = opts.stress,
            threatCount = opts.threatCount,
        })
        if rescued == true then
            Flee.EmitCarryingFleeBeat(record, nil, now)
        end
    end
    return true, record.fleeState
end

function Flee.Step(record, at, zombie)
    if type(record) ~= "table" or type(record.fleeState) ~= "table" or record.fleeState.active ~= true then
        return false, "not_fleeing"
    end
    local st = record.fleeState
    local now = nowMs(at)
    local rx = tonumber(record.x) or 0
    local ry = tonumber(record.y) or 0
    local nonPlayerOwned = not isPlayerOwnedRecord(record)

    -- For non-player-owned NPCs, flee directly away from the nearest live player
    -- and transition cleanly to abstract once >= 40m away (or stuck >= 8s past 22m).
    local dist
    if nonPlayerOwned then
        local px, py, pDist = findNearestPlayerCoords(record)
        if px and py and pDist then
            st.threatX = px
            st.threatY = py
            dist = pDist
        end
    end
    if dist == nil then
        local dx = rx - (tonumber(st.threatX) or rx)
        local dy = ry - (tonumber(st.threatY) or ry)
        dist = math.sqrt(dx * dx + dy * dy)
    end

    local safeDist = tonumber(st.safeDist) or DEFAULT_SAFE_DISTANCE
    local stuckLongEnough = nonPlayerOwned
        and (tonumber(st.stuckSinceAt) or 0) > 0
        and (now - st.stuckSinceAt) >= STUCK_ABSTRACT_MS
        and dist >= STUCK_ABSTRACT_MIN_DIST

    if dist >= safeDist or stuckLongEnough then
        st.active = false
        st.migrated = true
        if nonPlayerOwned then
            return abstractFleeingActor(record, st, at)
        end
        local fleeRescue = PNC.CarryService and PNC.CarryService.FleeRescue or nil
        if fleeRescue and type(fleeRescue.OnCarrierReachedSafety) == "function" then
            fleeRescue.OnCarrierReachedSafety(record, "flee_safe_arrival")
        end
        return true, "flee_safe_clear"
    end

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
            st.stuckSinceAt = st.stuckSinceAt or now
            needRecompute = true
        else
            st.stuckSinceAt = nil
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
