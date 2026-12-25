--[[
    PNC Path Service Lane
    Stable entry point for movement-lane state and intent consumption.
]]

PNC = PNC or {}
PNC.PathService = PNC.PathService or {}
PNC.PathService.Internal = PNC.PathService.Internal or {}

require "PNC/Core/Pathing/PNC_PathService/Lane/PNC_PathService_Lane_TraversalStatus"
require "PNC/Core/Pathing/PNC_PathService/Lane/PNC_PathService_Lane_StateDefaults"
require "PNC/Core/Pathing/PNC_PathService/Lane/PNC_PathService_Lane_StateOwnership"
-- [folded from PNC_PathService_Lane_State.lua]
-- Movement-lane schema initialization.

PNC = PNC or {}
PNC.PathService = PNC.PathService or {}
PNC.PathService.Internal = PNC.PathService.Internal or {}

local Internal = PNC.PathService.Internal

function Internal.ensureMoveLane(record)
    local runtime
    local lane
    if not record then
        return nil
    end
    record.runtime = record.runtime or {}
    runtime = record.runtime
    lane = runtime.pathing or {}
    runtime.pathing = lane
    Internal.ensureLaneRequestState(lane)
    Internal.ensureLaneProgressState(lane)
    Internal.ensureLaneNativeAndPresentationState(lane)
    Internal.ensureLaneTraversalAndFacingState(lane)
    return lane
end
require "PNC/Core/Pathing/PNC_PathService/Lane/PNC_PathService_Lane_NativeGoalBlock"
require "PNC/Core/Pathing/PNC_PathService/Lane/PNC_PathService_Lane_GoalState"
require "PNC/Core/Pathing/PNC_PathService/Lane/PNC_PathService_Lane_Intent"
