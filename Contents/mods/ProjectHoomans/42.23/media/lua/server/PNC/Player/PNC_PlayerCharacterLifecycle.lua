-- Stable player-character lifecycle entry point.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.PlayerCharacterLifecycle = PNC.PlayerCharacterLifecycle or {}
PNC.PlayerCharacterLifecycle.Internal =
    PNC.PlayerCharacterLifecycle.Internal or {}

local Lifecycle = PNC.PlayerCharacterLifecycle
Lifecycle.LastPumpAt = Lifecycle.LastPumpAt
Lifecycle.ValidatedUUIDByPlayer = Lifecycle.ValidatedUUIDByPlayer
    or setmetatable({}, { __mode = "k" })
Lifecycle.LastValidationAtByPlayer = Lifecycle.LastValidationAtByPlayer
    or setmetatable({}, { __mode = "k" })

require "PNC/Player/PlayerCharacterLifecycle/PNC_PlayerCharacterLifecycle_Core"
require "PNC/Player/PlayerCharacterLifecycle/PNC_PlayerCharacterLifecycle_Callbacks"
require "PNC/Player/PlayerCharacterLifecycle/PNC_PlayerCharacterLifecycle_Pump"
-- [folded from PNC_PlayerCharacterLifecycle_Startup.lua]
do
local Lifecycle = PNC.PlayerCharacterLifecycle
local H = Lifecycle.Internal

function Lifecycle.OnServerStarted(now)
    local identity = H.Service()
    if not identity then return false, "service_unavailable" end
    if not identity.Loaded then
        identity.Load()
    else
        identity.ResetRuntimeBindings("server_started")
    end
    if PNC.SocialProfiles and PNC.SocialProfiles.ResetRuntimePlayers then
        PNC.SocialProfiles.ResetRuntimePlayers()
    end
    Lifecycle.LastPumpAt = nil
    Lifecycle.ValidatedUUIDByPlayer = setmetatable({}, { __mode = "k" })
    Lifecycle.LastValidationAtByPlayer = setmetatable({}, { __mode = "k" })
    Lifecycle.Pump(now, true)
    return true
end

function H.OnInitGlobalModData()
    if H.Service() then H.Service().Load() end
end

if Events and Events.OnInitGlobalModData
    and not Lifecycle.GlobalModDataHookRegistered
then
    Events.OnInitGlobalModData.Add(H.OnInitGlobalModData)
    Lifecycle.GlobalModDataHookRegistered = true
end
if Events and Events.OnCreatePlayer
    and not Lifecycle.CreatePlayerHookRegistered
then
    Events.OnCreatePlayer.Add(Lifecycle.OnCreatePlayer)
    Lifecycle.CreatePlayerHookRegistered = true
end
if Events and Events.OnPlayerDeath
    and not Lifecycle.PlayerDeathHookRegistered
then
    Events.OnPlayerDeath.Add(Lifecycle.OnPlayerDeath)
    Lifecycle.PlayerDeathHookRegistered = true
end
end

return Lifecycle
