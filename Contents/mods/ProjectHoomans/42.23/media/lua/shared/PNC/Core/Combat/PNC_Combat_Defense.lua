-- Stable entry point for authoritative zombie-attack defense resolution.

PNC = PNC or {}
PNC.CombatDefense = PNC.CombatDefense or {}
PNC.CombatDefense.Internal = PNC.CombatDefense.Internal or {}

require "PNC/Core/Combat/PNC_Combat_Defense/PNC_Combat_Defense_State"
require "PNC/Core/Combat/PNC_Combat_Defense/PNC_Combat_Defense_DamageChance"
require "PNC/Core/Combat/PNC_Combat_Defense/PNC_Combat_Defense_NearMiss"
require "PNC/Core/Combat/PNC_Combat_Defense/PNC_Combat_Defense_DamageModel"
require "PNC/Core/Combat/PNC_Combat_Defense/PNC_Combat_Defense_Avoidance"
-- [folded from PNC_Combat_Defense_Resolve.lua]
local Defense = PNC.CombatDefense
local Internal = Defense.Internal
local Core = PNC.Core

function Defense.ResolveZombieAttack(record, npcBody, zombie, now, options)
    if Core and Core.IsAuthority and not Core.IsAuthority() then
        return true, {
            outcome = "not_authority",
            damageModel = Internal.DamageModelEnabled(),
        }
    end
    now = tonumber(now) or Core.Now()
    if Internal.DamageModelEnabled() then
        return Internal.ResolveDamageModelAttack(
            record, npcBody, zombie, now, options
        )
    end
    return Internal.ResolveAvoidanceAttack(
        record, npcBody, zombie, now, options
    )
end

return PNC.CombatDefense
