PNC = PNC or {}
PNC.Perception = PNC.Perception or {}
PNC.Perception.Internal = PNC.Perception.Internal or {}

local Perception = PNC.Perception
local Internal = Perception.Internal
local Core = PNC.Core
local Const = PNC.Const
local Stealth = PNC.Stealth

local function publishNPCGroupAlert(record, target)
    if target
        and (target.kind == "npc" or target.kind == "player")
        and Perception.PublishNPCGroupAlert
    then
        Perception.PublishNPCGroupAlert(
            record,
            target,
            Core.Now and Core.Now() or 0
        )
    end
end

local function hasPersonalEnemy(record)
    local relationships = record
        and record.social
        and record.social.relationships or {}
    local targetKey
    local relationship
    for targetKey, relationship in pairs(relationships) do
        if PNC.EntityRef
            and PNC.EntityRef.IsPlayer
            and PNC.EntityRef.IsPlayer(targetKey)
            and relationship
            and relationship.state == "enemy"
        then
            return true
        end
    end
    return false
end

function Perception.ResolveCompanionTarget(record)
    local owner
    local ownerThreatZombie
    local npcTarget
    local zombieTarget
    local hostileToOwnerNPC
    local hostileToOwnerZombie
    local immediateZombie
    local defenseRadius = Internal.GetCompanionDefenseRadius()

    local recentAttacker = Perception.ResolveRecentAttacker(
        record,
        Core.Now and Core.Now() or 0
    )
    if recentAttacker then return recentAttacker end
    owner = Core.ResolvePlayerByOnlineID(record.ownerOnlineID) or Core.ResolvePlayerByUsername(record.ownerUsername)
    immediateZombie = Perception.FindImmediateZombieThreat(record)
    if immediateZombie then
        return immediateZombie
    end
    if owner then
        ownerThreatZombie = Internal.FindZombieTargetingOwner(
            record,
            owner,
            defenseRadius
        )
        if ownerThreatZombie then
            return ownerThreatZombie
        end
    end

    if Stealth and Stealth.ShouldSuppressCompanionCombat and Stealth.ShouldSuppressCompanionCombat(record) then
        record.runtime = record.runtime or {}
        record.runtime.targetKind = "none"
        record.runtime.combatBlockReason = "follow_stealth_hidden"
        return nil
    end

    if Perception.FindAllyThreatAlert then
        local warnedTarget = Perception.FindAllyThreatAlert(record, defenseRadius, false)
        if warnedTarget then return warnedTarget end
    end

    if not record.hostility or record.hostility.attackNPCs ~= false then
        npcTarget = Perception.FindNearestEnemyNPC(record, defenseRadius)
    end
    zombieTarget = Perception.FindBestEnemyZombie(record, defenseRadius)
    if npcTarget or zombieTarget then
        return Internal.PickNearest(npcTarget, zombieTarget)
    end

    if owner then
        local ox = owner:getX()
        local oy = owner:getY()
        local oz = owner:getZ()
        -- When the follower is already within 4 tiles on the same floor, the
        -- NPC's own perception frame already covers the owner's immediate area.
        local dx = (tonumber(record.x) or ox) - ox
        local dy = (tonumber(record.y) or oy) - oy
        if math.abs((tonumber(record.z) or oz) - oz) < 1
            and ((dx * dx) + (dy * dy)) <= 16
        then
            return nil
        end
        record.runtime = record.runtime or {}
        local proxy = record.runtime._ownerPerceptionProxy
        if type(proxy) ~= "table" then
            proxy = { runtime = {} }
            record.runtime._ownerPerceptionProxy = proxy
        end
        proxy.id = record.id
        proxy.tacticalClass = record.tacticalClass
        proxy.x = ox
        proxy.y = oy
        proxy.z = oz
        proxy.hostility = record.hostility
        hostileToOwnerNPC = (not record.hostility or record.hostility.attackNPCs ~= false)
            and Perception.FindNearestEnemyNPC(proxy, defenseRadius)
        hostileToOwnerZombie = Perception.FindBestEnemyZombie(proxy, defenseRadius)
        return Internal.PickNearest(hostileToOwnerNPC, hostileToOwnerZombie)
    end

    return nil
end

-- NPC/player targets remain protective and relationship-scoped. Actual
-- zombies are always valid combat targets; direct attackers still win and
-- owner-defense remains the first companion target selection stage.
function Perception.ResolveCompanionProtectionTarget(record, ownerEngaged)
    local now = Core.Now and Core.Now() or 0
    local immediate = Perception.ResolveRecentAttacker(record, now)
    local owner
    local ownerThreat
    local npcGroupThreat
    if immediate then
        immediate.immediateSelfDefense = true
        return immediate
    end
    immediate = Perception.FindImmediateZombieThreat(record)
    if immediate then
        immediate.immediateSelfDefense = true
        return immediate
    end
    owner = Core.ResolvePlayerByOnlineID(record.ownerOnlineID)
        or Core.ResolvePlayerByUsername(record.ownerUsername)
    if owner then
        ownerThreat = Internal.FindZombieTargetingOwner(
            record,
            owner,
            Internal.GetCompanionDefenseRadius()
        )
        if ownerThreat then return ownerThreat end
    end
    if Perception.FindNPCGroupAlert then
        npcGroupThreat = Perception.FindNPCGroupAlert(
            record,
            Internal.GetCompanionDefenseRadius(),
            true
        )
        if npcGroupThreat then return npcGroupThreat end
    end
    if Perception.FindAllyThreatAlert then
        local warnedTarget = Perception.FindAllyThreatAlert(
            record,
            Internal.GetCompanionDefenseRadius(),
            false
        )
        if warnedTarget then return warnedTarget end
    end
    if ownerEngaged == true then
        return Perception.ResolveCompanionTarget(record)
    end
    return nil
end

function Perception.ResolveHostileTarget(record)
    if type(record) == "table" and type(record.fleeState) == "table"
        and record.fleeState.active == true
    then
        return nil
    end
    local hostileConfig = record and record.hostility or {}
    local factionID = PNC.Factions
        and PNC.Factions.GetFactionID
        and PNC.Factions.GetFactionID(record)
        or nil
    local npcTarget = nil
    local playerTarget = nil
    local zombieTarget = nil
    local immediateThreat = Perception.ResolveRecentAttacker(
        record,
        Core.Now and Core.Now() or 0
    ) or Perception.FindImmediateZombieThreat(record)

    if immediateThreat then
        publishNPCGroupAlert(record, immediateThreat)
        return immediateThreat
    end

    if Perception.FindAllyThreatAlert then
        local warnedTarget = Perception.FindAllyThreatAlert(
            record,
            tonumber(Const.ZOMBIE_TARGET_RADIUS) or 12,
            false
        )
        if warnedTarget then return warnedTarget end
    end

    if hostileConfig.attackNPCs ~= false then
        npcTarget = Perception.FindNearestEnemyNPC(record, 12)
    end
    -- Organizational hostility is resolved dynamically for each player by
    -- CanNPCTargetPlayer(). Do not let a cached compatibility flag prevent
    -- that authoritative check after a transfer or treaty change.
    if factionID
        or hostileConfig.attackPlayers ~= false
        or hasPersonalEnemy(record)
    then
        playerTarget = Perception.FindNearestEnemyPlayer(record, 12)
    end
    zombieTarget = Perception.FindBestEnemyZombie(record, Const.ZOMBIE_TARGET_RADIUS)

    local selectedTarget = Internal.PickNearest(
        Internal.PickNearest(npcTarget, playerTarget),
        zombieTarget
    )
    publishNPCGroupAlert(record, selectedTarget)
    return selectedTarget
end

function Perception.ResolveRoamingTarget(record, radius)
    if type(record) == "table" and type(record.fleeState) == "table"
        and record.fleeState.active == true
    then
        return nil
    end
    local hostility = record and record.hostility or {}
    local factionID = PNC.Factions
        and PNC.Factions.GetFactionID
        and PNC.Factions.GetFactionID(record)
        or nil
    local searchRadius = math.max(1, tonumber(radius) or Const.ROAM_TARGET_RADIUS or 12)
    local npcTarget = nil
    local playerTarget = nil
    local zombieTarget = nil
    local immediateThreat = Perception.ResolveRecentAttacker(
        record,
        Core.Now and Core.Now() or 0
    ) or Perception.FindImmediateZombieThreat(record, searchRadius)

    if immediateThreat then return immediateThreat end

    if Perception.FindAllyThreatAlert then
        local warnedTarget = Perception.FindAllyThreatAlert(
            record,
            searchRadius,
            false
        )
        if warnedTarget then return warnedTarget end
    end

    if hostility.attackNPCs ~= false then
        npcTarget = Perception.FindNearestEnemyNPC(record, searchRadius)
    end
    if factionID
        or hostility.attackPlayers == true
        or hasPersonalEnemy(record)
    then
        playerTarget = Perception.FindNearestEnemyPlayer(record, searchRadius)
    end
    zombieTarget = Perception.FindBestEnemyZombie(record, searchRadius)

    return Internal.PickNearest(Internal.PickNearest(npcTarget, playerTarget), zombieTarget)
end
