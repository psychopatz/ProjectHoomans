-- Puppet-owned NPC movement adapter.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

PNC = PNC or {}
PNC.Choreography = PNC.Choreography or {}
PNC.Choreography.NPCMovement = PNC.Choreography.NPCMovement or {}

local Adapter = PNC.Choreography.NPCMovement
local Anchors = PNC.Choreography.Anchors
local MoveIntent = PNC.BehaviorMoveIntent
local PathService = PNC.PathService
local NavigationRouter = PNC.NavigationRouter
local ActorControl = PNC.ActorControl

local function runtimeOf(record)
    if not record then return nil end
    record.runtime = record.runtime or {}
    return record.runtime
end

local function targetPoint(target)
    return Anchors.WorldPoint(target)
end

local function intentBelongs(intent, sessionID)
    return intent
        and tostring(intent.choreographySessionId or "")
            == tostring(sessionID or "")
end

local function sameNumber(left, right)
    if left == nil or right == nil then return left == right end
    return tonumber(left) == tonumber(right)
end

local function intentMatchesClaim(intent, claim, sessionID)
    return intentBelongs(intent, sessionID)
        and claim ~= nil
        and tostring(intent.reason or "")
            == tostring(claim.reason or "")
        and sameNumber(intent.x, claim.requestedX)
        and sameNumber(intent.y, claim.requestedY)
        and sameNumber(intent.z, claim.requestedZ)
end

function Adapter.IsOwned(record, sessionID)
    local runtime = record and record.runtime or nil
    local claim = runtime and runtime.choreographyMovement or nil
    return claim ~= nil
        and tostring(claim.sessionId or "") == tostring(sessionID or "")
end

local function needsCloseApproach(session)
    local plan = session and session.plan or nil
    local frame = session and session.blueprint
        and session.blueprint.anchorFrame or nil
    local interactionDist = plan and tonumber(plan.interactionDistance) or nil
    if interactionDist and interactionDist <= 0.85 then return true end
    if frame and frame.allowOverlap == true then return true end
    local actors = session and session.blueprint and session.blueprint.actors
    if type(actors) == "table" then
        for _, def in pairs(actors) do
            if def and type(def.coupling) == "table"
                and def.coupling.disableCollision ~= false
            then
                return true
            end
        end
    end
    local beats = session and session.blueprint and session.blueprint.beats
    if type(beats) == "table" then
        for i = 1, #beats do
            if beats[i] and beats[i].disableCollision == true then
                return true
            end
        end
    end
    return false
end

local function snapBodyToTarget(record, body, target)
    if not body or not target then return end
    if body.setX then body:setX(target.x) end
    if body.setY then body:setY(target.y) end
    if body.setLx then body:setLx(target.x) end
    if body.setLy then body:setLy(target.y) end
    if record then
        record.x = target.x
        record.y = target.y
    end
end

local function holdArrivedBody(session, record, body)
    if MoveIntent and MoveIntent.Hold then
        local owner = ActorControl and ActorControl.MakeOwner
            and ActorControl.MakeOwner(session.sessionId)
            or {
                kind = "choreography",
                sessionId = tostring(session.sessionId),
            }
        MoveIntent.Hold(record, "choreography_arrived", owner)
    end
    if body then
        if body.setPath2 then body:setPath2(nil) end
        if body.getPathFindBehavior2 then
            local pfb = body:getPathFindBehavior2()
            if pfb and pfb.cancel then pfb:cancel() end
            if pfb and pfb.reset then pfb:reset() end
        end
        if body.setMoving then body:setMoving(false) end
        if body.setTarget then body:setTarget(nil) end
    end
end

function Adapter.HoldForFacing(session, actor)
    if type(session) ~= "table" or type(actor) ~= "table" then return false end
    local record = actor.record
    local body = actor.body
    if not record or not body then return false end
    holdArrivedBody(session, record, body)
    if actor.target and Anchors and Anchors.IsAt and not Anchors.IsAt(body, actor.target, 0.15) then
        local target = targetPoint(actor.target)
        if target then snapBodyToTarget(record, body, target) end
    end
    return true
end

function Adapter.Start(session, actor)
    if type(session) ~= "table" or type(actor) ~= "table" then
        return false, "npc_movement_arguments_invalid"
    end
    local record = actor.record
    local body = actor.body
    local target = targetPoint(actor.target)
    if not record or not body or not target then
        return false, "npc_movement_actor_unavailable"
    end
    local runtime = runtimeOf(record)
    local claim = runtime.choreographyMovement
    if claim and tostring(claim.sessionId or "")
        ~= tostring(session.sessionId or "")
    then
        return false, "npc_movement_owned_by_other"
    end

    local tx = target.x
    local ty = target.y
    local tz = target.z
    local stopDistance = session.plan
        and tonumber(session.plan.movementStopDistance)
        or 0.65
    local policyName
    local providerName
    local policy
    local steeringTarget
    local navigation
    local ownershipReason = "choreography:" .. tostring(session.sessionId)
    local owner = ActorControl and ActorControl.MakeOwner
        and ActorControl.MakeOwner(session.sessionId)
        or {
            kind = "choreography",
            sessionId = tostring(session.sessionId),
        }
    if NavigationRouter and NavigationRouter.Resolve then
        policyName, providerName, policy = NavigationRouter.Resolve(
            record,
            "choreography:" .. tostring(session.sessionId),
            { navigationPolicy = "local" },
            body
        )
        if providerName ~= NavigationRouter.DIRECT_PROVIDER
            and NavigationRouter.GetSteeringTarget
        then
            steeringTarget = NavigationRouter.GetSteeringTarget(
                record,
                body,
                {
                    x = tx,
                    y = ty,
                    z = tz,
                    mode = "walk",
                    stopDistance = stopDistance,
                },
                policyName,
                providerName,
                policy,
                owner
            )
        end
        if steeringTarget then
            tx = steeringTarget.x or tx
            ty = steeringTarget.y or ty
            tz = steeringTarget.z or tz
        end
        if providerName ~= NavigationRouter.DIRECT_PROVIDER then
            navigation = {
                navigationPolicy = policyName,
                navigationProvider = providerName,
                finalX = target.x,
                finalY = target.y,
                finalZ = target.z,
                waypointIndex = steeringTarget
                    and steeringTarget.waypointIndex or nil,
                steeringIndex = steeringTarget
                    and steeringTarget.steeringIndex or nil,
                steeringKind = steeringTarget
                    and steeringTarget.steeringKind or nil,
            }
        end
    end

    local accepted
    local movementState
    if MoveIntent and MoveIntent.RequestMove then
        accepted, movementState = MoveIntent.RequestMove(
            record,
            tx,
            ty,
            tz,
            "walk",
            stopDistance,
            ownershipReason,
            navigation,
            owner
        )
    elseif PathService and PathService.MoveToward then
        accepted, movementState = PathService.MoveToward(
            record,
            body,
            tx,
            ty,
            tz,
            "walk",
            stopDistance,
            ownershipReason,
            navigation,
            owner
        )
    else
        return false, "npc_movement_service_unavailable"
    end
    if accepted ~= true then
        return false, movementState or "npc_movement_request_rejected"
    end

    local closeApproach = needsCloseApproach(session)
    if closeApproach then
        -- Close-range & tethered scenes (kiss, hold-hands, drag, carry) sit
        -- inside PZ's default character collision cylinder (~0.60+ tiles).
        -- Disable collision on all session actors during approach so NPC-to-NPC
        -- and Player-to-NPC partners never push each other back.
        for _, participant in pairs(session.actors or {}) do
            if participant and participant.body
                and participant.body.setCollidable
            then
                participant.body:setCollidable(false)
                participant.collisionDisabled = true
            end
            if participant and participant.kind == "nearby_live_npc"
                and participant.body and participant.body.setTarget
            then
                participant.body:setTarget(nil)
            end
        end
    end
    local intent = runtime.moveIntent
    if intent then
        intent.choreographySessionId = tostring(session.sessionId)
        intent.choreographyRevision = tonumber(session.revision) or 0
    end
    runtime.choreographyMovement = {
        sessionId = tostring(session.sessionId),
        targetX = target.x,
        targetY = target.y,
        targetZ = target.z,
        requestedX = tx,
        requestedY = ty,
        requestedZ = tz,
        reason = ownershipReason,
        closeApproach = closeApproach,
        startedAt = PNC.Core and PNC.Core.Now and PNC.Core.Now() or 0,
    }
    actor.movementOwned = true
    actor.lastReason = movementState or "npc_movement_requested"
    return true, movementState or "npc_movement_requested"
end

function Adapter.Observe(session, actor)
    if type(session) ~= "table" or type(actor) ~= "table" then
        return false, "npc_movement_arguments_invalid"
    end
    if actor.arrived == true then
        return true, "arrived"
    end
    local record = actor.record
    local body = actor.body
    local runtime = record and record.runtime or nil
    local claim = runtime and runtime.choreographyMovement or nil
    if not claim
        or tostring(claim.sessionId or "")
            ~= tostring(session.sessionId or "")
    then
        return false, "npc_movement_ownership_lost"
    end
    local intent = runtime and runtime.moveIntent or nil
    if not intent then
        return false, "npc_movement_intent_lost"
    end
    if not intentMatchesClaim(intent, claim, session.sessionId) then
        return false, "npc_movement_intent_replaced"
    end
    local arrivalTol = session.plan.arrivalTolerance or session.plan.tolerance
    if Anchors.IsAt(body, actor.target, arrivalTol) then
        holdArrivedBody(session, record, body)
        actor.arrived = true
        actor.state = "arrived"
        actor.lastReason = "npc_arrived"
        return true, "arrived"
    end
    if claim.closeApproach == true then
        local snapTol = math.max(tonumber(arrivalTol) or 0.20, 0.70)
        if Anchors.IsAt(body, actor.target, snapTol) then
            local target = targetPoint(actor.target)
            snapBodyToTarget(record, body, target)
            holdArrivedBody(session, record, body)
            actor.arrived = true
            actor.state = "arrived"
            actor.lastReason = "npc_arrived_close_snap"
            return true, "arrived"
        end
    end
    if body and body.getActionStateName
        and tostring(body:getActionStateName() or "") == "bumped"
    then
        if body.setBumpType then body:setBumpType("") end
        if body.setVariable then body:setVariable("BumpAnimFinished", true) end
    end
    actor.lastReason = "npc_moving"
    return true, "moving"
end

function Adapter.Release(session, actor)
    if type(session) ~= "table" or type(actor) ~= "table" then
        return false, "npc_movement_arguments_invalid"
    end
    local record = actor.record
    local runtime = record and record.runtime or nil
    local claim = runtime and runtime.choreographyMovement or nil
    if not claim
        or tostring(claim.sessionId or "")
            ~= tostring(session.sessionId or "")
    then
        return false, "npc_movement_not_owned"
    end
    local intent = runtime.moveIntent
    if intentMatchesClaim(intent, claim, session.sessionId)
        and MoveIntent and MoveIntent.Hold
    then
        MoveIntent.Hold(
            record,
            "choreography_release",
            ActorControl and ActorControl.MakeOwner
                and ActorControl.MakeOwner(session.sessionId)
                or {
                    kind = "choreography",
                    sessionId = tostring(session.sessionId),
                }
        )
    end
    runtime.choreographyMovement = nil
    actor.movementOwned = false
    actor.lastReason = "npc_movement_released"
    return true, "released"
end

return Adapter
