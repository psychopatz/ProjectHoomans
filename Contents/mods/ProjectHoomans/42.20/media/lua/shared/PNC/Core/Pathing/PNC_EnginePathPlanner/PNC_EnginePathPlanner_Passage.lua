-- Scripted passage handoff from native path ownership.

local Planner = PNC.EnginePathPlanner
local Internal = Planner.Internal

function Internal.HandoffUpcomingPassage(record, body, navigation)
    local handled
    local state
    if not Internal.StageUpcomingPathPassage
        or not Internal.StageUpcomingPathPassage(
            record,
            body,
            navigation
        )
    then
        return false, nil
    end
    local groupNav = PNC.GroupNavigationService
    local now = PNC.Core and PNC.Core.Now and PNC.Core.Now() or 0
    if groupNav and groupNav.AcquirePassageSlot and navigation.upcomingPassage then
        local granted, holdTarget = groupNav.AcquirePassageSlot(
            record,
            body,
            navigation.upcomingPassage,
            now
        )
        if not granted and holdTarget then
            Internal.ClearEngineRequest(body, navigation)
            local lane = record and record.runtime and record.runtime.pathing or nil
            if lane then
                lane.blockedStepToX = nil
                lane.blockedStepFromX = nil
                lane.lastProgressAt = now
                lane.lastGoalProgressAt = now
                lane.noProgressCount = 0
                lane.ownerMode = "passage_queued"
                lane.queuedPassageHold = {
                    x = holdTarget.x,
                    y = holdTarget.y,
                    z = holdTarget.z or 0,
                    passage = navigation.upcomingPassage,
                    queuedAt = now,
                    nextProbeAt = now + 250,
                    expiresAt = now + 3500,
                }
            end
            navigation.lastPlanReason = "passage_queued"
            navigation.steeringKind = "passage_queued"
            return true, "passage_queued"
        end
    end
    Internal.ClearEngineRequest(body, navigation)
    if PNC.PathService and PNC.PathService.AdvanceScriptedPassage then
        handled, state = PNC.PathService.AdvanceScriptedPassage(
            record,
            body,
            "engine_passage_handoff"
        )
        return true, state or (handled
            and "native_passage_handoff"
            or "native_passage_waiting")
    end
    return true, "native_passage_waiting"
end
