-- Engine-object access shared by player-hit policy, reports, and application.

PNC = PNC or {}
PNC.PlayerDamage = PNC.PlayerDamage or {}
PNC.PlayerDamage.Internal = PNC.PlayerDamage.Internal or {}

local Runtime = PNC.PlayerDamage.Internal.Runtime
    or {}
PNC.PlayerDamage.Internal.Runtime = Runtime

local Const = PNC.Const

function Runtime.GetModData(character)
    return character and character.getModData
        and character:getModData() or nil
end

function Runtime.GetFullType(item)
    return item and item.getFullType
        and tostring(item:getFullType() or "") or ""
end

function Runtime.IsRangedWeapon(weapon)
    if not weapon then
        return false
    end
    if weapon.isRanged then
        local ok
        local result
        ok, result = pcall(weapon.isRanged, weapon)
        if ok then
            return result == true
        end
    end
    return weapon.getSubCategory
        and tostring(weapon:getSubCategory() or "") == "Firearm"
end

function Runtime.IsBareHandsFullType(fullType)
    fullType = tostring(fullType or "")
    return fullType == "" or fullType == "Base.BareHands"
end

function Runtime.IsShove(attacker, weapon, damage)
    if attacker and attacker.isDoShove then
        local ok
        local result
        ok, result = pcall(attacker.isDoShove, attacker)
        if ok and result == true then
            return true
        end
    end
    if attacker and attacker.isPerformingShoveAnimation then
        local ok
        local result
        ok, result = pcall(attacker.isPerformingShoveAnimation, attacker)
        if ok and result == true then
            return true
        end
    end
    if attacker and attacker.getVariableBoolean then
        local ok
        local result
        ok, result = pcall(attacker.getVariableBoolean, attacker, "bDoShove")
        if ok and result == true then
            return true
        end
    end
    return (weapon == nil or Runtime.IsBareHandsFullType(Runtime.GetFullType(weapon)))
        and (tonumber(damage) or 0) <= 0
end

function Runtime.GrantHitReactionLease(zombie, isShove)
    local modData = Runtime.GetModData(zombie)
    if not modData then return false end
    local now = PNC.Core and PNC.Core.Now and tonumber(PNC.Core.Now())
        or (getTimestampMs and tonumber(getTimestampMs())) or 0
    local durationMs = isShove == true and 600 or 450
    local untilMs = now + durationMs
    if untilMs > (tonumber(modData.PNC_PlayerHitReactionUntil) or 0) then
        modData.PNC_PlayerHitReactionUntil = untilMs
    end
    if zombie.setUseless then
        pcall(zombie.setUseless, zombie, false)
    end
    return true
end

function Runtime.RestoreEngineBuffer(zombie, record)
    local health = record and record.health or nil
    local buffer
    if not zombie or not zombie.setHealth
        or (record and record.alive == false)
    then
        return
    end
    buffer = health and health.state == "incapacitated"
        and Const.INCAPACITATED_ENGINE_BUFFER
        or Const.DEFAULT_ENGINE_BUFFER
    zombie:setHealth(tonumber(buffer) or 1000)
end
