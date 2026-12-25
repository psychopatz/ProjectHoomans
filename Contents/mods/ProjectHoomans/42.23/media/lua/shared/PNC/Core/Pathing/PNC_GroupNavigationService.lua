-- Unified Group & Faction Navigation Service (SP/MP identical).
-- Unifies AI factions, player colonists/followers, and convoys under one
-- adaptive subgroup corridor pipeline with interior-safe formation slots,
-- doorway bottleneck reservation tokens, and Priority 0-4 preemption.

PNC = PNC or {}
PNC.GroupNavigationService = PNC.GroupNavigationService or {}
PNC.GroupNavigationService.Internal = PNC.GroupNavigationService.Internal or {}

-- [folded from PNC_GroupNavigationService_Preemption.lua]
-- Unified Group Navigation: strict Priority 0-4 preemption & rejoin contract.

PNC = PNC or {}
PNC.GroupNavigationService = PNC.GroupNavigationService or {}
PNC.GroupNavigationService.Internal = PNC.GroupNavigationService.Internal or {}

local GroupNav = PNC.GroupNavigationService
local Internal = GroupNav.Internal

GroupNav.PRIORITY_SAFETY = 0
GroupNav.PRIORITY_COMBAT = 1
GroupNav.PRIORITY_TASK = 2
GroupNav.PRIORITY_EGRESS = 3
GroupNav.PRIORITY_TRANSIT = 4

local PRIORITY_TO_STATE = {
    [0] = "suspended",
    [1] = "detached_combat",
    [2] = "detached_task",
    [3] = "local_egress",
    [4] = "active",
}

function Internal.GetCoordinator()
    return PsychopatzCore
        and PsychopatzCore.Travel
        and PsychopatzCore.Travel.GroupCorridorCoordinator
        or nil
end

function GroupNav.NotifyPreemption(record, priority, reason, now)
    if not record then return false end
    local prio = math.max(0, math.min(4, math.floor(tonumber(priority) or 4)))
    record.runtime = record.runtime or {}
    local prev = record.runtime.groupPreemption
    local prevPrio = prev and tonumber(prev.priority) or 4
    now = tonumber(now) or (PNC.Core and PNC.Core.Now and PNC.Core.Now()) or 0

    if prio == 4 then
        if prev and prevPrio < 4 then
            record.runtime.groupRejoinPending = true
        end
        record.runtime.groupPreemption = nil
    else
        record.runtime.groupPreemption = {
            priority = prio,
            reason = tostring(reason or "preempted"),
            at = now,
        }
    end

    local coord = Internal.GetCoordinator()
    local groupKey = record.runtime.groupNavKey
    if coord and groupKey and record.id ~= nil then
        local group = coord.Get(groupKey)
        if group then
            local state = PRIORITY_TO_STATE[prio] or "active"
            coord.SetMemberState(group, record.id, state, reason, now)
        end
    end
    return true
end

function GroupNav.IsCollectiveAllowed(record, policyName)
    if not record then return false end
    if tostring(policyName or "") == "combat" then
        return false
    end
    local runtime = record.runtime
    if runtime then
        local pre = runtime.groupPreemption
        if pre and (tonumber(pre.priority) or 4) <= 2 then
            return false
        end
        if runtime.target ~= nil or runtime.attackAction ~= nil then
            return false
        end
        if runtime.vehiclePassenger and runtime.vehiclePassenger.active == true then
            return false
        end
    end
    local ac = PNC.ActorControl
    if ac then
        if ac.IsTetheredPassenger and ac.IsTetheredPassenger(record) == true then
            return false
        end
        if ac.IsPuppetOwned and ac.IsPuppetOwned(record) == true
            and not (ac.IsLocomotiveCarrier and ac.IsLocomotiveCarrier(record))
        then
            return false
        end
    end
    return true
end
require "PNC/Core/Pathing/PNC_GroupNavigationService/PNC_GroupNavigationService_Bottleneck"
require "PNC/Core/Pathing/PNC_GroupNavigationService/PNC_GroupNavigationService_Formation"
require "PNC/Core/Pathing/PNC_GroupNavigationService/PNC_GroupNavigationService_Clustering"
require "PNC/Core/Pathing/PNC_GroupNavigationService/PNC_GroupNavigationService_Portal"

return PNC.GroupNavigationService
