-- Server-authoritative combat outcome resolution.

PNC = PNC or {}
PNC.CombatResolution = PNC.CombatResolution or {}

do
    local Resolution = PNC.CombatResolution
    local function enabled(accessor, fallback)
        local settings = PNC.Sandbox
        if settings and type(settings[accessor]) == "function" then
            return settings[accessor]() == true
        end
        return fallback == true
    end

    function Resolution.IsWeaponDamageEnabled()
        return enabled("NPCWeaponDamageEnabled", true)
    end

    function Resolution.IsAmmoConsumptionEnabled()
        return enabled("NPCAmmoConsumptionEnabled", false)
    end

    function Resolution.IsWeaponConditionEnabled()
        return enabled("NPCWeaponConditionLossEnabled", false)
    end

    function Resolution.ArePlayerWoundsEnabled()
        return enabled("NPCPlayerWoundsEnabled", true)
    end
end
require "PNC/Core/Combat/CombatResolution/PNC_CombatResolution_RangedOutcome"
require "PNC/Core/Combat/CombatResolution/PNC_CombatResolution_MeleeOutcome"
require "PNC/Core/Combat/CombatResolution/PNC_CombatResolution_Weapon"
require "PNC/Core/Combat/CombatResolution/PNC_CombatResolution_Resources"
require "PNC/Core/Combat/CombatResolution/PNC_CombatResolution_HitEvent"
require "PNC/Core/Combat/CombatResolution/PNC_CombatResolution_Player"
require "PNC/Core/Combat/CombatResolution/PNC_CombatResolution_NPC"
require "PNC/Core/Combat/CombatResolution/PNC_CombatResolution_Zombie"
require "PNC/Core/Combat/CombatResolution/PNC_CombatResolution_Target"

return PNC.CombatResolution
