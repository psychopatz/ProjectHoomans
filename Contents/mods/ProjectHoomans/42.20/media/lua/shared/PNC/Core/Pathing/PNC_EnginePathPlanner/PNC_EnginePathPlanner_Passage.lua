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
    if groupNav and groupNav.AcquirePassageSlot and navigation.upcomingPassage then
        local granted, holdTarget = groupNav.AcquirePassageSlot(
            record,
            body,
            navigation.upcomingPassage,
            PNC.Core and PNC.Core.Now and PNC.Core.Now() or 0
        )
        if not granted and holdTarget then
            local lane = record and record.runtime and record.runtime.pathing or nil
            if lane then
                lane.blockedStepToX = nil
                lane.blockedStepFromX = nil
                lane.ownerMode = "passage_queued"
                lane.queuedPassageHold = holdTarget
            end
            navigation.lastPlanReason = "passage_queued"
            return false, "passage_queued"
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
