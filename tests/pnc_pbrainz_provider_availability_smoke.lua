local T = require "tests/support/test"
T.addPackagePaths()
local mem, StoreManager = T.installMemoryStorage()

local originalCore = PsychopatzCore
local originalPNC = PNC
local originalClock = getTimeInMillis

PsychopatzCore = {
    Bridge = {
        GetRuntimeInfo = function()
            return { runtime_id = "runtime-current" }
        end,
    },
    BridgeBootstrap = {
        IsEnabled = function() return true end,
    },
}
PNC = { PBrainZ = {} }
getTimeInMillis = function() return 5000 end

local Runtime = T.load(
    "ProjectHoomans",
    "client",
    "PNC/Integrations/PBrainZ/PNC_PBrainZ_Runtime.lua"
)
local statePath = "bridge/state/provider_state.json"
local markerPath = "bridge/state/provider_state.ready.txt"
StoreManager.saveLocalText("core", statePath,
    "{\"runtime_id\":\"runtime-current\",\"status\":\"ready\",\"ready\":true,\"heartbeat_ms\":4000}")
StoreManager.saveLocalText("core", markerPath, "runtime-current")

local ready = Runtime.GetProviderStatus()
T.equal(ready.ready, true, "fresh matching worker heartbeat is ready")
T.equal(Runtime.IsProviderAvailable(), true,
    "runtime exposes the provider availability gate")

StoreManager.saveLocalText("core", statePath,
    "{\"runtime_id\":\"runtime-current\",\"status\":\"ready\",\"ready\":true,\"heartbeat_ms\":0}")
local stale = Runtime.GetProviderStatus()
T.equal(stale.ready, false, "stale heartbeat disables the remote route")
T.equal(stale.reason, "heartbeat_stale", "stale heartbeat is diagnosable")

StoreManager.saveLocalText("core", statePath,
    "{\"runtime_id\":\"runtime-old\",\"status\":\"ready\",\"ready\":true,\"heartbeat_ms\":4000}")
StoreManager.saveLocalText("core", markerPath, "runtime-old")
local oldRuntime = Runtime.GetProviderStatus()
T.equal(oldRuntime.ready, false, "old game runtime cannot enable the provider")
T.equal(oldRuntime.reason, "stale_runtime", "runtime mismatch is diagnosable")

StoreManager.deleteLocal("core", statePath)
StoreManager.deleteLocal("core", markerPath)
local stopped = Runtime.GetProviderStatus()
T.equal(stopped.ready, false, "missing worker heartbeat disables the provider")

PsychopatzCore = originalCore
PNC = originalPNC
getTimeInMillis = originalClock

T.finish("pnc_pbrainz_provider_availability_smoke")
