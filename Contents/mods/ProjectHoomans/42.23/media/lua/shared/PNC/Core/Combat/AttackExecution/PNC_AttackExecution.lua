--[[
    PNC Attack Execution
    Loads the committed-attack lifecycle in dependency order.
]]

PNC = PNC or {}
PNC.Combat = PNC.Combat or {}
PNC.Combat.Internal = PNC.Combat.Internal or {}

local Combat = PNC.Combat
local Internal = Combat.Internal

Internal.AttackExecution = Internal.AttackExecution or {}

require "PNC/Core/Combat/AttackExecution/PNC_AttackExecution_Targeting"
require "PNC/Core/Combat/AttackExecution/PNC_AttackExecution_Lifecycle"
-- [folded from PNC_AttackExecution_Damage.lua]
do
-- Damage service adapters and weapon-condition handling.

local Combat = PNC.Combat
local Internal = Combat.Internal
local AttackExecution = Internal.AttackExecution
local Resolution = PNC.CombatResolution

function AttackExecution.applyWeaponWear(record, zombie, weaponItem)
    weaponItem = weaponItem
        or (Internal.resolveWeaponItem and Internal.resolveWeaponItem(record, zombie))
        or nil
    if Resolution and Resolution.ApplyWeaponConditionLoss then
        Resolution.ApplyWeaponConditionLoss(record, weaponItem)
    end
end

function Internal.applyDamageToZombie(record, attackerZombie, target, damage, attackType, weaponItem, weaponFullType, attackKind, extra)
    if not Resolution or not Resolution.ApplyTargetDamage then
        return false, "damage_service_unavailable"
    end
    weaponItem = weaponItem
        or (Internal.resolveWeaponItem and Internal.resolveWeaponItem(record, attackerZombie))
        or nil
    return Resolution.ApplyTargetDamage(record, attackerZombie, target, {
        damage = damage,
        attackType = attackType,
        attackKind = attackKind or attackType,
        weaponItem = weaponItem,
        weaponFullType = weaponFullType,
        tagTeamStomp = type(extra) == "table" and extra.tagTeamStomp == true or false,
    })
end
end
require "PNC/Core/Combat/AttackExecution/PNC_AttackExecution_HitResolution"
require "PNC/Core/Combat/AttackExecution/PNC_AttackExecution_Pump"

return Combat
