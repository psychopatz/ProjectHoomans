local BodyBinding = require "PNC/PresenceSync/PNC_MultiplayerBodyBinding_Runtime"
--[[
    PNC Client Presence Sync
    Public facade, shared reconciliation state, and client event wiring.
]]

PNC = PNC or {}
PNC.ClientPresenceSync = PNC.ClientPresenceSync or {}

local Sync = PNC.ClientPresenceSync
local Core = PNC.Core
local ClientState = PNC.Network and PNC.Network.ClientState

Sync.BodyByID = Sync.BodyByID or {}
Sync.BodyByOnlineID = Sync.BodyByOnlineID or {}
Sync.BodyByInstanceID = Sync.BodyByInstanceID or {}
Sync.BodyByLease = Sync.BodyByLease or {}
Sync.FacingByID = Sync.FacingByID or {}
Sync.UnresolvedLogAtByID = Sync.UnresolvedLogAtByID or {}
Sync.MotionLogByID = Sync.MotionLogByID or {}
Sync.PrunedRevisionByID = Sync.PrunedRevisionByID or {}
Sync.LocalSnapshotAtByID = Sync.LocalSnapshotAtByID or {}
Sync.RemoteSnapshotStateByID = Sync.RemoteSnapshotStateByID or {}
Sync.Internal = Sync.Internal or {}
Sync.lastBodyScanAt = Sync.lastBodyScanAt or 0
Sync.lastLocalSnapshotBuildAt = Sync.lastLocalSnapshotBuildAt or 0
Sync.lastLocalVisualMaintainAt = Sync.lastLocalVisualMaintainAt or 0
Sync.lastRemoteSnapshotStatePruneAt =
    Sync.lastRemoteSnapshotStatePruneAt or 0

require "PNC/PresenceSync/PNC_ClientPresenceRuntime"
require "PNC/PresenceSync/PNC_ClientPresenceFacing"
require "PNC/ActionProps/PNC_ClientActionProps"
require "PNC/PresenceSync/PresenceVisuals/PNC_ClientPresenceVisuals"
require "PNC/PresenceSync/PNC_ClientPresenceBodies"
require "PNC/PresenceSync/ClientNativePathController/PNC_ClientNativePathController"
require "PNC/PresenceSync/PNC_ClientZombieAggroController"
require "PNC/PresenceSync/PNC_ClientZombieStimulus"
require "PNC/PresenceSync/PNC_ClientPresenceTick"

local function onResetLua()
    BodyBinding.Reset()
    Sync.BodyByID = {}
    Sync.BodyByOnlineID = {}
    Sync.BodyByInstanceID = {}
    Sync.BodyByLease = {}
    Sync.FacingByID = {}
    Sync.UnresolvedLogAtByID = {}
    Sync.MotionLogByID = {}
    Sync.PrunedRevisionByID = {}
    Sync.LocalSnapshotAtByID = {}
    Sync.RemoteSnapshotStateByID = {}
    Sync.hasLocalIncapacitatedSnapshots = nil
    Sync.lastBodyScanAt = 0
    Sync.lastLocalSnapshotBuildAt = 0
    Sync.lastLocalVisualMaintainAt = 0
    Sync.lastRemoteSnapshotStatePruneAt = 0
    if Sync.Internal.ResetClientZombieAggro then
        Sync.Internal.ResetClientZombieAggro()
    end
    if Sync.Internal.ResetClientZombieStimulus then
        Sync.Internal.ResetClientZombieStimulus()
    end
    if Sync.Internal.ResetClientBandageVisuals then
        Sync.Internal.ResetClientBandageVisuals()
    end
    if Sync.Internal.ClearNativePathControllers then
        Sync.Internal.ClearNativePathControllers()
    end
end

function Sync.OnReplicaVisualUpdate(zombie)
    local modData
    local id
    local snapshot
    if not zombie
        or not Core
        or not Core.IsClientOnly
        or Core.IsClientOnly() ~= true
    then
        return
    end
    BodyBinding.Observe(zombie)
    modData = zombie.getModData
        and zombie:getModData() or nil
    id = modData and modData.PNC_NPC == true
        and modData.PNC_UUID or nil
    snapshot = id and ClientState
        and ClientState.snapshots
        and ClientState.snapshots[tostring(id)]
        or nil
    if not snapshot
        or BodyBinding.Resolve(snapshot) ~= zombie
        or snapshot.interestDetailed == false
        or snapshot.presenceState
            ~= PNC.Const.PRESENCE_LIVE
        or snapshot.alive == false
    then
        return
    end
    if Sync.Internal.EnsureReplicaClothingSnapshot then
        Sync.Internal.EnsureReplicaClothingSnapshot(
            snapshot,
            zombie
        )
    end
    if Sync.Internal.SyncBandageVisuals then
        Sync.Internal.SyncBandageVisuals(zombie, snapshot)
    end
end

local _cpsTickBus = PsychopatzCore and PsychopatzCore.TickBus or nil
if not _cpsTickBus then
    local ok, mod = pcall(require, "PsychopatzCore/Events/PC_TickBus")
    _cpsTickBus = (PsychopatzCore and PsychopatzCore.TickBus)
        or (ok and type(mod) == "table" and mod.TickBus) or nil
end
if _cpsTickBus and type(_cpsTickBus.Subscribe) == "function" then
    _cpsTickBus.Subscribe("pnc.client_presence_sync", Sync.OnTick, { priority = 30 })
end

if PNC.ZombieUpdateDispatcher and PNC.ZombieUpdateDispatcher.Subscribe then
    Sync.ReplicaVisualUpdateHandler = Sync.OnReplicaVisualUpdate
    PNC.ZombieUpdateDispatcher.Subscribe("client.replica_visual", Sync.OnReplicaVisualUpdate, {
        scope = "all",
        priority = 40,
        isActive = function()
            return Core and Core.IsClientOnly and Core.IsClientOnly() == true
        end,
    })
elseif Events and Events.OnZombieUpdate then
    if Sync.ReplicaVisualUpdateHandler then
        Events.OnZombieUpdate.Remove(
            Sync.ReplicaVisualUpdateHandler
        )
    end
    Sync.ReplicaVisualUpdateHandler =
        Sync.OnReplicaVisualUpdate
    Events.OnZombieUpdate.Add(
        Sync.ReplicaVisualUpdateHandler
    )
end

if Events and Events.OnResetLua then
    Events.OnResetLua.Add(onResetLua)
end
if Events and Events.OnMainMenuEnter then
    Events.OnMainMenuEnter.Add(onResetLua)
end

-- Connection lifecycle clears only transient binding state; full-sync retries
-- within an existing connection must not reset incarnation freshness.
if Events and Events.OnDisconnect then Events.OnDisconnect.Add(BodyBinding.Reset) end
if Events and Events.OnGameStart then Events.OnGameStart.Add(BodyBinding.Reset) end
