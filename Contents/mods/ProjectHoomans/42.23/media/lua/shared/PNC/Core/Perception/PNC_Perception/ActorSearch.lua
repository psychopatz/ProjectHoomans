PNC = PNC or {}
PNC.Perception = PNC.Perception or {}
PNC.Perception.Internal = PNC.Perception.Internal or {}

local Perception = PNC.Perception
local Internal = Perception.Internal
local Core = PNC.Core
local Const = PNC.Const
local Spatial = PNC.SpatialIndex
local Registry = PNC.Registry
local Relationships = PNC.Relationships
local CompatibilityTargeting = PNC.Compatibility
    and PNC.Compatibility.Targeting
local BUDGETED_LOS_OPTS = { budgeted = true }

local function recordVisibleNPC(observer, target, candidate)
    local semantics = PNC.ConvoEngine
    local evidence = semantics and semantics.CognitionEvidence or nil
    if evidence and type(evidence.RecordVisibleNPC) == "function" then
        evidence.RecordVisibleNPC(observer, target, candidate)
    end
end

function Perception.FindNearestEnemyPlayer(record, radius)
    radius = tonumber(radius) or Const.ZOMBIE_TARGET_RADIUS
    local players = Spatial.QueryPlayers(record.x, record.y, radius)
    local best = nil
    local i
    local player
    local distSq
    local visible
    local visibilityKind
    local candidate

    local svc = PNC.PerceptionService
    local useCone = svc and type(svc.PassesBodyVisionCone) == "function"
    local observer = useCone and Registry and Registry.GetLiveZombie
        and Registry.GetLiveZombie(record.id) or nil
    local profile = useCone and svc.GetProfile and svc.GetProfile(record) or nil
    local recent = record and record.runtime and record.runtime.recentThreat or nil
    local activeTarget = record and record.runtime and record.runtime.target or nil
    local radiusSq = radius * radius
    for i = 1, #players do
        player = players[i]
        if player and player:isAlive()
            and math.abs(player:getZ() - record.z) < 1
        then
            distSq = Core.DistanceSq(record.x, record.y, player:getX(), player:getY())
            local factionEnemy = distSq <= radiusSq and (
                not PNC.Factions
                or not PNC.Factions.CanNPCTargetPlayer
                or PNC.Factions.CanNPCTargetPlayer(
                    record,
                    player
                )
            )
            if factionEnemy then
                visible = false
                visibilityKind = nil
                local pOid = player.getOnlineID and player:getOnlineID() or nil
                local pUname = player.getUsername and player:getUsername() or nil
                local isEngaged = (recent and recent.kind == "player"
                        and ((pOid ~= nil and tostring(recent.onlineID or "") == tostring(pOid))
                            or (pUname ~= nil and tostring(recent.username or "") == tostring(pUname))))
                    or (activeTarget and activeTarget.kind == "player"
                        and ((pOid ~= nil and tostring(activeTarget.onlineID or "") == tostring(pOid))
                            or (pUname ~= nil and tostring(activeTarget.username or "") == tostring(pUname))))
                    or (Perception.IsWarnedThreat ~= nil
                        and ((pOid ~= nil and Perception.IsWarnedThreat(record, "player", pOid) == true)
                            or (pUname ~= nil and Perception.IsWarnedThreat(record, "player", pUname) == true)))
                local inCone = not useCone
                    or svc.PassesBodyVisionCone(record, player, profile, observer, {
                        radius = radius,
                        bypassCone = isEngaged == true,
                    })
                if inCone then
                    visible, visibilityKind = Perception.CanSeeWorldObject(record, player, BUDGETED_LOS_OPTS)
                    if visibilityKind == "los_budget_deferred" then break end
                end
                if visible then
                    candidate = {
                        kind = "player",
                        player = player,
                        onlineID = player:getOnlineID(),
                        username = player:getUsername(),
                        x = player:getX(),
                        y = player:getY(),
                        z = player:getZ(),
                        distSq = distSq,
                        visible = true,
                        visibilityKind = visibilityKind,
                        lastSeenAt = Core.Now(),
                    }
                    candidate.threatening = Perception.IsTargetThreatening(record, candidate)
                    best = Internal.PickNearest(best, candidate)
                end
            end
        end
    end
    if CompatibilityTargeting
        and CompatibilityTargeting.FindNearestEnemy
    then
        best = Internal.PickNearest(
            best,
            CompatibilityTargeting.FindNearestEnemy(record, radius)
        )
    end
    return best
end

function Perception.FindNearestEnemyNPC(record, radius)
    radius = tonumber(radius) or Const.ZOMBIE_TARGET_RADIUS
    local npcs = Spatial.QueryNPCs(record.x, record.y, radius)
    local best = nil
    local i
    local target
    local targetZombie
    local distSq
    local visible
    local visibilityKind
    local candidate

    local svc = PNC.PerceptionService
    local useCone = svc and type(svc.PassesBodyVisionCone) == "function"
    local observer = useCone and Registry and Registry.GetLiveZombie
        and Registry.GetLiveZombie(record.id) or nil
    local profile = useCone and svc.GetProfile and svc.GetProfile(record) or nil
    local recent = record and record.runtime and record.runtime.recentThreat or nil
    local recentNpcId = recent and recent.kind == "npc" and tostring(recent.id or "") or nil
    local activeNpcId = record and record.runtime and record.runtime.target
        and record.runtime.target.kind == "npc" and tostring(record.runtime.target.id or "") or nil

    local radiusSq = radius * radius
    local selfId = tostring(record.id or "")
    for i = 1, #npcs do
        target = npcs[i]
        if target and target.alive ~= false
            and tostring(target.id or "") ~= selfId
            and math.abs((tonumber(target.z) or 0) - (tonumber(record.z) or 0)) < 1
        then
            distSq = Core.DistanceSq(record.x, record.y, target.x, target.y)
            if distSq <= radiusSq and Internal.IsRecordEnemy(record, target) then
                targetZombie = Registry and Registry.GetLiveZombie
                    and Registry.GetLiveZombie(target.id) or nil
                if targetZombie then
                    visible = false
                    visibilityKind = nil
                    local tid = tostring(target.id or "")
                    local isEngaged = tid ~= "" and (
                        tid == recentNpcId
                        or tid == activeNpcId
                        or (Perception.IsWarnedThreat ~= nil
                            and Perception.IsWarnedThreat(record, "npc", tid) == true)
                    )
                    local inCone = not useCone
                        or svc.PassesBodyVisionCone(record, targetZombie, profile, observer, {
                            radius = radius,
                            bypassCone = isEngaged,
                        })
                    if inCone then
                        visible, visibilityKind = Perception.CanSeeWorldObject(record, targetZombie, BUDGETED_LOS_OPTS)
                        if visibilityKind == "los_budget_deferred" then break end
                    end
                    if visible then
                        recordVisibleNPC(record, target, {
                            distanceSq = distSq,
                            visibilityKind = visibilityKind,
                            source = "perception",
                        })
                        candidate = {
                            kind = "npc",
                            id = target.id,
                            x = target.x,
                            y = target.y,
                            z = target.z,
                            distSq = distSq,
                            visible = true,
                            visibilityKind = visibilityKind,
                            lastSeenAt = Core.Now(),
                        }
                        candidate.threatening = Perception.IsTargetThreatening(
                            record, candidate)
                        best = Internal.PickNearest(best, candidate)
                    end
                end
            end
        end
    end
    if CompatibilityTargeting
        and CompatibilityTargeting.FindNearestEnemy
    then
        best = Internal.PickNearest(
            best,
            CompatibilityTargeting.FindNearestEnemy(record, radius)
        )
    end
    return best
end

-- Direct NPC aggression is a self-defense signal, not ordinary NPC hunting.
-- Keep it independent of attackNPCs so passive survivors still respond to an
-- enemy that is already targeting them.
function Perception.FindImmediateNPCThreat(record, radius)
    local npcs
    local best = nil
    local limit
    local limitSq
    local i
    local target
    local targetBody
    local visible
    local visibilityKind
    local x
    local y
    local z
    local distSq
    local candidate

    if not record or not Spatial or not Spatial.QueryNPCs then
        return nil
    end
    limit = tonumber(radius)
        or math.max(
            tonumber(Const.TARGET_IMMEDIATE_THREAT_RADIUS) or 6,
            tonumber(Const.RANGED_RANGE) or 6
        )
    limit = math.max(1, limit)
    limitSq = limit * limit
    npcs = Spatial.QueryNPCs(record.x, record.y, limit)

    local selfId = tostring(record.id or "")
    local enemyCheck = Relationships and Relationships.AreNPCsEnemies or nil
    local ignorePolicyOpts = { ignoreAttackNPCPolicy = true }
    for i = 1, #(npcs or {}) do
        target = npcs[i]
        if target and tostring(target.id or "") ~= selfId
            and target.alive ~= false
            and enemyCheck
            and enemyCheck(record, target, ignorePolicyOpts)
        then
            targetBody = Registry
                and Registry.GetLiveZombie
                and Registry.GetLiveZombie(target.id)
                or nil
            if targetBody then
                x = targetBody:getX()
                y = targetBody:getY()
                z = targetBody:getZ()
                distSq = Core.DistanceSq(record.x, record.y, x, y)
                if distSq <= limitSq and math.abs(z - record.z) < 1 then
                    visible, visibilityKind = Perception.CanSeeWorldObject(
                        record,
                        targetBody,
                        BUDGETED_LOS_OPTS
                    )
                    if visibilityKind == "los_budget_deferred" then
                        break
                    end
                    if visible then
                        recordVisibleNPC(record, target, {
                            distanceSq = distSq,
                            visibilityKind = visibilityKind,
                            source = "immediate_threat_perception",
                        })
                        candidate = {
                            kind = "npc",
                            id = target.id,
                            x = x,
                            y = y,
                            z = z,
                            distSq = distSq,
                            visible = true,
                            visibilityKind = visibilityKind
                                or "immediate_npc_threat",
                            lastSeenAt = Core.Now(),
                        }
                        candidate.threatening = Perception.IsTargetThreatening
                            and Perception.IsTargetThreatening(record, candidate)
                            or false
                        if candidate.threatening == true then
                            candidate.immediateSelfDefense = true
                            best = Internal.PickNearest(best, candidate)
                        end
                    end
                end
            end
        end
    end
    return best
end
