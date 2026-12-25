-- Stable social-event hooks entry point.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.SocialEventHooks = PNC.SocialEventHooks or {}

require "PNC/Social/SocialEventHooks/PNC_SocialEventHooks_Core"
require "PNC/Social/SocialEventHooks/PNC_SocialEventHooks_RescueContributions"
require "PNC/Social/SocialEventHooks/PNC_SocialEventHooks_Treatment"
-- [folded from PNC_SocialEventHooks_Encounter.lua]
PNC = PNC or {}
PNC.SocialEventHooks = PNC.SocialEventHooks or {}
PNC.SocialEventHooksInternal = PNC.SocialEventHooksInternal or {}

local Hooks = PNC.SocialEventHooks
local H = PNC.SocialEventHooksInternal
local EntityRef = PNC.EntityRef
local Core = PNC.Core

function Hooks.OnThreatNeutralized(spec)
    if PNC.PlayerCharacterDebug
        and PNC.PlayerCharacterDebug.LogCombat
    then
        PNC.PlayerCharacterDebug.LogCombat({
            callback = "threat_neutralization",
            event = "OnThreatNeutralized",
            worldAgeHours = spec and spec.occurredAt
                or H.WorldAgeHours(),
            threatID = spec and spec.threatID,
            result = "received",
        })
    end
    if not H.Enabled()
        or not PNC.SocialEncounterTracker
        or not PNC.SocialEncounterTracker.OnThreatNeutralized
    then
        return false, "feature_disabled"
    end
    return PNC.SocialEncounterTracker.OnThreatNeutralized(spec)
end

function Hooks.OnCombatEncounterEnded(encounterID, occurredAt)
    if not H.Enabled()
        or not PNC.SocialEncounterTracker
        or not PNC.SocialEncounterTracker.EndEncounter
    then
        return false, "feature_disabled"
    end
    return PNC.SocialEncounterTracker.EndEncounter(
        encounterID,
        occurredAt
    )
end
require "PNC/Social/SocialEventHooks/PNC_SocialEventHooks_ThreatAttribution"
require "PNC/Social/SocialEventHooks/PNC_SocialEventHooks_CombatAdapter"
require "PNC/Social/SocialEventHooks/PNC_SocialEventHooks_DamageAdapter"
require "PNC/Social/SocialEventHooks/PNC_SocialEventHooks_DownedDistress"
require "PNC/Social/SocialEventHooks/PNC_SocialEventHooks_LeaderLoss"
require "PNC/Social/SocialEventHooks/PNC_SocialEventHooks_ClientKill"

return PNC.SocialEventHooks
