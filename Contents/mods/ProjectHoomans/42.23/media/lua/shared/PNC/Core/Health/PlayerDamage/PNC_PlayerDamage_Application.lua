-- Authoritative application of an already-admitted player hit.

PNC = PNC or {}
PNC.PlayerDamage = PNC.PlayerDamage or {}
PNC.PlayerDamage.Internal = PNC.PlayerDamage.Internal or {}

local PlayerDamage = PNC.PlayerDamage
local Internal = PlayerDamage.Internal
local Runtime = Internal.Runtime
local Core = PNC.Core
local Const = PNC.Const
local Health = PNC.Health
local Network = PNC.Network

local function notifyAssaultSemantics(methodName, record, attacker, spec)
    local semantics = PNC and PNC.ConvoEngine and PNC.ConvoEngine.PlayerAssaultReactions or nil
    if type(semantics) ~= "table" or type(semantics[methodName]) ~= "function" then
        return false
    end
    local ok = pcall(semantics[methodName], record, attacker, spec)
    return ok == true
end

function PlayerDamage.Apply(record, zombie, attacker, weapon,
    reportedDamage, source, options)
    local amount
    local applied
    local usedCombatService = false
    local isShove
    if not record or not zombie then
        return false, "missing_target"
    end
    if not Core or type(Core.IsAuthority) ~= "function"
        or not Core.IsAuthority()
    then
        return false, "not_authority"
    end
    isShove = type(options) == "table" and options.isShove == true
        or (Runtime.IsShove and Runtime.IsShove(attacker, weapon, reportedDamage) == true)
        or false
    if not PlayerDamage.CanDamageRecord(record, attacker) then
        Runtime.RestoreEngineBuffer(zombie, record)
        if PlayerDamage.IsFriendlyOwner(record, attacker)
            and PNC.LiveBodyControl
            and PNC.LiveBodyControl.RecoverGroundedBody
        then
            PNC.LiveBodyControl.RecoverGroundedBody(
                record,
                zombie,
                "friendly_owner_hit"
            )
        end
        if attacker then
            notifyAssaultSemantics("OnFriendlyPushOrStrike", record, attacker, {
                isShove = isShove,
                weapon = weapon,
                weaponFullType = Runtime.GetFullType(weapon),
                damage = tonumber(reportedDamage) or 0,
                source = source,
            })
        end
        return false, "colonist_protected"
    end
    local targetDowned = (record.health and record.health.state == "incapacitated")
        or (zombie.isOnFloor and zombie:isOnFloor() == true)
        or (zombie.isProne and zombie:isProne() == true)
        or (zombie.isCrawling and zombie:isCrawling() == true)
        or false
    -- Standing player shoves are knockback/interrupts, never lethal weapon-scaled
    -- hits. Only ground stomps against an already-downed/prone NPC deal boot damage.
    if isShove == true and not targetDowned then
        Runtime.RestoreEngineBuffer(zombie, record)
        if record.alive ~= false then
            if Runtime.GrantHitReactionLease then
                Runtime.GrantHitReactionLease(zombie, true)
            end
            if attacker then
                local hostileClass = Const and Const.TACTICAL_CLASS_HOSTILE or "hostile"
                local method = record.tacticalClass == hostileClass
                    and "OnHostileAttackedByPlayer"
                    or "OnFriendlyPushOrStrike"
                notifyAssaultSemantics(method, record, attacker, {
                    isShove = true,
                    weapon = weapon,
                    weaponFullType = Runtime.GetFullType(weapon),
                    damage = 0,
                    source = source,
                })
            end
            return true, "shoved"
        end
        return false, "invalid_target"
    end
    if isShove == true and targetDowned then
        amount = PlayerDamage.ScaleStompDamage
            and PlayerDamage.ScaleStompDamage(attacker, reportedDamage)
            or 8
    else
        amount = PlayerDamage.ScaleDamage(reportedDamage, weapon)
    end
    if amount <= 0 then
        Runtime.RestoreEngineBuffer(zombie, record)
        if isShove == true and attacker and record.alive ~= false then
            if Runtime.GrantHitReactionLease then
                Runtime.GrantHitReactionLease(zombie, true)
            end
            local hostileClass = Const and Const.TACTICAL_CLASS_HOSTILE or "hostile"
            local method = record.tacticalClass == hostileClass
                and "OnHostileAttackedByPlayer"
                or "OnFriendlyPushOrStrike"
            notifyAssaultSemantics(method, record, attacker, {
                isShove = true,
                weapon = weapon,
                weaponFullType = Runtime.GetFullType(weapon),
                damage = tonumber(reportedDamage) or 0,
                source = source,
            })
            return true, "shoved"
        end
        return false, "invalid_damage"
    end
    if PNC.CombatResolution and PNC.CombatResolution.ApplyTargetDamage then
        usedCombatService = true
        local isStomp = isShove == true
        local effectiveWeapon = isStomp and nil or weapon
        local effectiveWeaponType = isStomp and "Base.BareHands" or Runtime.GetFullType(weapon)
        local isBareHands = isStomp
            or (Runtime.IsBareHandsFullType and Runtime.IsBareHandsFullType(effectiveWeaponType) == true)
        applied = PNC.CombatResolution.ApplyTargetDamage(nil, attacker, {
            kind = "npc",
            id = record.id,
        }, {
            damage = amount,
            attackType = (not isStomp and Runtime.IsRangedWeapon(weapon))
                and "ranged" or "melee",
            attackKind = isStomp and "stomp" or tostring(source or "player_weapon"),
            woundType = isBareHands and "bruise" or nil,
            attackerKind = "player",
            attackerOnlineID = attacker and attacker.getOnlineID
                and attacker:getOnlineID() or nil,
            attackerUsername = attacker and attacker.getUsername
                and attacker:getUsername() or nil,
            weaponItem = effectiveWeapon,
            weaponFullType = effectiveWeaponType,
            x = attacker and attacker.getX and attacker:getX() or nil,
            y = attacker and attacker.getY and attacker:getY() or nil,
            z = attacker and attacker.getZ and attacker:getZ() or nil,
        })
    else
        applied = Health.ApplyDamage(record, zombie, {
            amount = amount,
            type = tostring(source or "player_weapon"),
            attackerKind = "player",
            attackerOnlineID = attacker and attacker.getOnlineID
                and attacker:getOnlineID() or nil,
            attackerUsername = attacker and attacker.getUsername
                and attacker:getUsername() or nil,
            weaponFullType = Runtime.GetFullType(weapon),
        }) == true
    end
    Runtime.RestoreEngineBuffer(zombie, record)
    if applied and record.alive ~= false and Runtime.GrantHitReactionLease then
        Runtime.GrantHitReactionLease(zombie, isShove)
    end
    if applied and record.alive ~= false and not usedCombatService then
        local nowMs = Core and Core.Now and Core.Now() or 0
        if PNC.ConflictPolicy
            and type(PNC.ConflictPolicy.OnDamageEvent) == "function"
        then
            PNC.ConflictPolicy.OnDamageEvent(record, attacker, {
                now = nowMs,
                attackerKind = "player",
                damage = tonumber(amount) or 0,
            })
        elseif PNC.CombatMoraleService
            and type(PNC.CombatMoraleService.OnActorDamaged) == "function"
        then
            PNC.CombatMoraleService.OnActorDamaged(record, attacker, {
                now = nowMs,
                attackerKind = "player",
                damage = tonumber(amount) or 0,
            })
        end
    end
    if applied
        and PNC.Factions
        and PNC.Factions.OnPlayerAggression
    then
        local at = getGameTime and getGameTime()
            and getGameTime().getWorldAgeHours
            and getGameTime():getWorldAgeHours() or 0
        PNC.Factions.OnPlayerAggression(
            attacker,
            record,
            at,
            {
                killed = record.alive == false,
                severe = (tonumber(amount) or 0)
                    >= (
                        PNC.FactionBalance
                        and PNC.FactionBalance.Get(
                            "severeAttackDamageThreshold"
                        ) or 25
                    ),
                damage = tonumber(amount) or 0,
                callback = "player_weapon_hit",
            }
        )
    end
    if applied
        and PNC.SocialEventHooksInternal
        and PNC.SocialEventHooksInternal.RecordPlayerDamagedNPC
    then
        pcall(
            PNC.SocialEventHooksInternal.RecordPlayerDamagedNPC,
            attacker,
            record,
            {
                amount = amount,
                damage = amount,
                attackType = Runtime.IsRangedWeapon(weapon)
                    and "ranged" or "melee",
                attackKind = tostring(source or "player_weapon"),
                source = source,
            }
        )
    end
    if applied and not usedCombatService and Network and Network.BroadcastRecord then
        Network.BroadcastRecord(record, "player_damage")
    end
    return applied, applied and "damaged" or "damage_rejected"
end
