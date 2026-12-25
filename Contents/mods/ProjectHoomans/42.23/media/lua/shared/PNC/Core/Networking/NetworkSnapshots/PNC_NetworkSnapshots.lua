--[[
    PNC Networking - Network Snapshots
    Canonical entry point for serialized NPC state views.
]]

PNC = PNC or {}
PNC.Network = PNC.Network or {}
PNC.Network.Internal = PNC.Network.Internal or {}

local Network = PNC.Network
local Internal = Network.Internal

Internal.SnapshotParts = Internal.SnapshotParts or {}

require "PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_Presentation"
require "PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_RuntimeSummaries"
require "PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_VisualState_MotionContext"
require "PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_VisualState_Context"
require "PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_VisualState_Payload"
require "PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_VisualState"
require "PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_PathDebugState"
Internal.CombatDebugTarget = {
    Core = PNC.Core,
    Registry = PNC.Registry,
}
require "PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_CombatDebugTargetResolver"
require "PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_CombatDebugObservations"
require "PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_CombatDebugState_Temporal"
require "PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_CombatDebugState_Context"
require "PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_CombatDebugState_TacticalPayload"
require "PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_CombatDebugState_AttackPayload"
do
    --[[
        PNC Network Snapshots - Combat Debug State Payload
        Composes the stable combat diagnostics projection.
    ]]

    local Network = PNC.Network
    local Parts = Network.Internal.SnapshotParts

    if not Parts.BuildCombatDebugTacticalPayload then
        require "PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_CombatDebugState_TacticalPayload"
    end

    if not Parts.BuildCombatDebugAttackPayload then
        require "PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_CombatDebugState_AttackPayload"
    end

    function Parts.BuildCombatDebugPayload(context)
        local payload = {}
        local tacticalPayload = Parts.BuildCombatDebugTacticalPayload(context)
        local attackPayload = Parts.BuildCombatDebugAttackPayload(context)
        local key

        for key, value in pairs(tacticalPayload) do
            payload[key] = value
        end
        for key, value in pairs(attackPayload) do
            payload[key] = value
        end
        return payload
    end
end
do
    --[[
        PNC Network Snapshots - Combat Debug State
        Serializes tactical, defensive, aiming, and attack diagnostics.
    ]]

    local Network = PNC.Network
    local Parts = Network.Internal.SnapshotParts
    local Diagnostics = PNC.PerformanceScalingDiagnostics
    if not Parts.BuildCombatDebugContext then
        require "PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_CombatDebugState_Context"
    end
    local buildCombatDebugContext = Parts.BuildCombatDebugContext
    local buildCombatDebugPayload = Parts.BuildCombatDebugPayload

    function Parts.BuildCombatDebugState(record, combat, firearmState)
        local timingName
        local timingStart
        if Diagnostics and Diagnostics.BeginTiming then
            timingName, timingStart = Diagnostics.BeginTiming(
                "Network.Snapshot.Part.CombatDebugState"
            )
        end
        local context = buildCombatDebugContext(record, combat, firearmState)
        local snapshot = buildCombatDebugPayload(context)
        if Diagnostics and Diagnostics.EndTiming then
            Diagnostics.EndTiming(timingName, timingStart)
        end
        return snapshot
    end
end
require "PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_DetailedDebugState"
require "PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_RosterPayloads"
require "PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_DetailedPayloads"
require "PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_CharacterPayload"
require "PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_PresencePayload"
require "PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_DomainDeltas"

return Network
