-- Server-authoritative task lease composition root.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.TaskLeaseService = PNC.TaskLeaseService or {}

local Leases = PNC.TaskLeaseService
Leases.Internal = Leases.Internal or {}
Leases.ByID = Leases.ByID or {}
Leases.ByNPC = Leases.ByNPC or {}
Leases.Active = Leases.Active or {}
Leases.ActiveIndex = Leases.ActiveIndex or {}
Leases.PHASES = { ASSIGNED = true, TRAVEL = true, WAITING = true,
    WORKING = true, CANCELLING = true, ATOMIC_COMMIT = true,
    COMPLETING = true, DONE = true }
Leases.PHASE_ALIASES = {
    WAITING_FOR_WORLD = "WAITING",
    WORLD_EFFECT_PENDING = "WAITING",
}
Leases.TRANSITIONS = {
    ASSIGNED = { TRAVEL = true, WAITING = true, WORKING = true,
        CANCELLING = true, ATOMIC_COMMIT = true, COMPLETING = true },
    TRAVEL = { TRAVEL = true, WAITING = true, WORKING = true,
        CANCELLING = true, ATOMIC_COMMIT = true, COMPLETING = true },
    WAITING = { TRAVEL = true, WAITING = true, WORKING = true,
        CANCELLING = true, ATOMIC_COMMIT = true, COMPLETING = true },
    WORKING = { TRAVEL = true, WAITING = true, WORKING = true,
        CANCELLING = true, ATOMIC_COMMIT = true, COMPLETING = true },
    ATOMIC_COMMIT = { WORKING = true, COMPLETING = true },
    CANCELLING = { CANCELLING = true, COMPLETING = true },
    COMPLETING = { COMPLETING = true, DONE = true },
    DONE = { DONE = true },
}

require "PNC/Tasking/PNC_TaskLeaseService_Context"
require "PNC/Tasking/PNC_TaskLeaseService_Creation"
-- [inlined from PNC_TaskLeaseService_Queries.lua]
-- Lease lookup and invariant queries.

function Leases.Get(id) return Leases.ByID[tostring(id or "")] end
function Leases.ForNPC(id) return Leases.Get(Leases.ByNPC[tostring(id or "")]) end

function Leases.CheckInvariants()
    for id, lease in pairs(Leases.ByID) do
        if tostring(lease.leaseId) ~= tostring(id)
            or Leases.ByNPC[lease.npcId] ~= lease.leaseId
            or Leases.ActiveIndex[lease.leaseId] == nil
        then
            return false, "LEASE_INDEX_MISMATCH"
        end
    end
    for npcId, leaseId in pairs(Leases.ByNPC) do
        local lease = Leases.ByID[leaseId]
        if not lease or tostring(lease.npcId) ~= tostring(npcId) then
            return false, "LEASE_NPC_INDEX_MISMATCH"
        end
    end
    return true
end

function Leases.Count()
    local count = 0
    for _, _ in pairs(Leases.ByID) do count = count + 1 end
    return count
end
require "PNC/Tasking/PNC_TaskLeaseService_Cancellation"
require "PNC/Tasking/PNC_TaskLeaseService_Release"

return Leases
