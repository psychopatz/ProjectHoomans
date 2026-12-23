-- Single standardized conflict & hostility policy for Project Hoomans.
--
-- Replaces scattered ad-hoc reads of tacticalClass, isHostile, attackPlayers,
-- attackNPCs, factionSelfDefenseUntil, and toll standoffs with ONE O(1)
-- relation evaluator consumed by Relationships, Factions, Perception, and Tolls.

PNC = PNC or {}
PNC.ConflictPolicy = PNC.ConflictPolicy or {}

local Policy = PNC.ConflictPolicy

local function nowMs()
    return PNC.Core and PNC.Core.Now and tonumber(PNC.Core.Now()) or 0
end

local function tacticalClassOf(record)
    if PNC.Types and type(PNC.Types.ResolveTacticalClass) == "function" then
        return PNC.Types.ResolveTacticalClass(record)
    end
    return type(record) == "table" and tostring(record.tacticalClass or "neutral") or "neutral"
end

local function factionIDOf(actor)
    if type(actor) ~= "table" then return nil end
    local factions = PNC.Factions
    if factions and type(factions.GetFactionID) == "function" then
        local fid = factions.GetFactionID(actor)
        if fid and tostring(fid) ~= "" then return tostring(fid) end
    end
    local raw = actor.factionID or actor.factionId
        or (actor.affiliation and (actor.affiliation.factionID or actor.affiliation.factionId))
    if raw and tostring(raw) ~= "" then return tostring(raw) end
    return nil
end

local function isPlayerObject(actor)
    if actor == nil then return false end
    if type(actor) == "userdata" then return true end
    if type(actor) == "table" then
        return actor.isPlayer == true
            or (actor.id == nil and (type(actor.getUsername) == "function" or type(actor.getOnlineID) == "function"))
    end
    return false
end

local function isPlayerCompanion(record)
    if type(record) ~= "table" then return false end
    return record.recruited == true
        or (record.ownerUsername ~= nil and tostring(record.ownerUsername) ~= "")
        or (record.ownerOnlineID ~= nil)
        or (record.ownerPlayerKey ~= nil and tostring(record.ownerPlayerKey) ~= "")
end

local function playerEntityKeyOf(actor)
    if isPlayerObject(actor) then
        if PNC.PlayerCharacters and type(PNC.PlayerCharacters.GetEntityKey) == "function" then
            return PNC.PlayerCharacters.GetEntityKey(actor)
        elseif actor.getUsername then
            local u = tostring(actor:getUsername() or "")
            if u ~= "" then return "player:" .. u end
        elseif type(actor) == "table" and (actor._username or actor.username or actor.key) then
            if actor.key then return tostring(actor.key) end
            return "player:" .. tostring(actor._username or actor.username)
        end
    elseif type(actor) == "table" and isPlayerCompanion(actor) then
        return actor.ownerPlayerKey
            or (actor.ownerUsername and ("player:" .. tostring(actor.ownerUsername)))
    end
    return nil
end

local function playerDiplomacyFactionID(actor)
    local factions = PNC.Factions
    if not factions or type(factions.GetDiplomacyFactionForPlayerKey) ~= "function" then
        return nil
    end
    local key = playerEntityKeyOf(actor)
    if not key then return nil end
    local fac = factions.GetDiplomacyFactionForPlayerKey(key)
    return fac and fac.id or nil
end

local function isPeacefulTollLooter(record, otherActor, otherFid)
    if type(record) ~= "table" then return false end
    local factions = PNC.Factions
    if not factions or type(factions.IsLooterTollFaction) ~= "function" then
        return false
    end
    local fid = factionIDOf(record)
    if not fid then return false end
    local fac = factions.Registry and factions.Registry.byID
        and factions.Registry.byID[fid] or nil
    if not fac or not factions.IsLooterTollFaction(fac) then return false end

    local now = nowMs()
    local rt = record.runtime
    local otherIsPlayer = isPlayerObject(otherActor)
    if otherIsPlayer then
        -- A looter already engaged with a neutral NPC must NOT short-circuit
        -- onto an uninvolved bystander player. Only break bystander/toll hold-fire
        -- against the player if the player actually provoked or is already the
        -- active target of this looter (or their faction is at war).
        local provoked = (type(record.hostility) == "table" and record.hostility.provokedByPlayer == true)
            or (type(rt) == "table" and rt.provokedByPlayer == true)
        if provoked then
            return false
        end
        if type(rt) == "table" then
            local curTarget = rt.combatTarget or rt.target
            if curTarget ~= nil and isPlayerObject(curTarget) then
                return false
            end
        end
    elseif type(rt) == "table" then
        if (tonumber(rt.factionSelfDefenseUntil) or 0) > now then
            return false
        end
        if rt.attackAction ~= nil then
            return false
        end
    end
    if otherFid and factions.AreAtWar and factions.AreAtWar(fid, otherFid) then
        return false
    end
    local otherPlayerFac = playerDiplomacyFactionID(otherActor)
    if otherPlayerFac and factions.AreAtWar and factions.AreAtWar(fid, otherPlayerFac) then
        return false
    end
    return true
end

---Single O(1) relation evaluator between any observer NPC and target (NPC or Player).
---Returns: stance ("self" | "allied" | "fleeing" | "standoff_toll" | "hostile" | "neutral"), reason
function Policy.EvaluateRelation(observer, target, opts)
    opts = type(opts) == "table" and opts or {}
    if not observer or not target then
        return "neutral", "missing_actor"
    end
    local targetIsPlayer = isPlayerObject(target)
    if not targetIsPlayer
        and tostring(observer.id or "") ~= ""
        and tostring(observer.id or "") == tostring(target.id or "")
    then
        return "self", "same_actor"
    end

    -- 1. Actively fleeing or surrendering observers do not initiate offensive engagements.
    local now = nowMs()
    if type(observer) == "table" and opts.ignoreFleeState ~= true then
        if type(observer.fleeState) == "table" and observer.fleeState.active == true then
            return "fleeing", "observer_fleeing"
        end
        if type(observer.runtime) == "table"
            and (tonumber(observer.runtime.surrenderingUntil) or 0) > now
        then
            return "fleeing", "observer_surrendering"
        end
    end
    -- 1.5. Symmetric surrender protection: hold fire on a surrendering human
    -- target while the player mercy decision window is active.
    if not targetIsPlayer
        and type(target) == "table"
        and opts.ignoreFleeState ~= true
        and type(target.runtime) == "table"
        and (tonumber(target.runtime.surrenderingUntil) or 0) > now
    then
        return "fleeing", "target_surrendering"
    end

    -- 2. Active looter toll standoff holds fire on BOTH sides.
    if PNC.FactionTolls and type(PNC.FactionTolls.IsStandoffActive) == "function"
        and PNC.FactionTolls.IsStandoffActive(observer, target) == true
    then
        return "standoff_toll", "active_toll_standoff"
    end

    local factions = PNC.Factions
    local obsFid = factionIDOf(observer)
    local tgtFid = targetIsPlayer and playerDiplomacyFactionID(target) or factionIDOf(target)

    -- 2.5. Active one-shot surrender ceasefire holds fire on BOTH sides (player & NPC-vs-NPC) until broken/expired.
    if PNC.CeasefireService and type(PNC.CeasefireService.IsCeasefireActive) == "function" then
        local cf = PNC.CeasefireService
        local playerKey = playerEntityKeyOf(target)
        if playerKey then
            if (obsFid and cf.IsCeasefireActive(playerKey, obsFid) == true)
                or (observer.id and cf.IsCeasefireActive(playerKey, tostring(observer.id)) == true)
            then
                return "neutral", "active_ceasefire"
            end
        end
        local obsPlayerKey = playerEntityKeyOf(observer)
        if obsPlayerKey and not targetIsPlayer then
            if (tgtFid and cf.IsCeasefireActive(obsPlayerKey, tgtFid) == true)
                or (target.id and cf.IsCeasefireActive(obsPlayerKey, tostring(target.id)) == true)
            then
                return "neutral", "active_ceasefire"
            end
        end
        if not targetIsPlayer and not obsPlayerKey then
            local obsId = observer.id and tostring(observer.id) or nil
            local tgtId = target.id and tostring(target.id) or nil
            if (obsId and tgtId and cf.IsCeasefireActive(obsId, tgtId) == true)
                or (obsId and tgtFid and cf.IsCeasefireActive(obsId, tgtFid) == true)
                or (tgtId and obsFid and cf.IsCeasefireActive(tgtId, obsFid) == true)
                or (obsFid and tgtFid and obsFid ~= tgtFid and cf.IsCeasefireActive(obsFid, tgtFid) == true)
            then
                return "neutral", "active_ceasefire"
            end
        end
    end

    -- 3. Same faction / allied factions / companion-to-owner are always allied.
    if obsFid and tgtFid then
        if obsFid == tgtFid then
            return "allied", "same_faction"
        end
        if factions and type(factions.AreAllied) == "function"
            and factions.AreAllied(obsFid, tgtFid) == true
        then
            return "allied", "allied_factions"
        end
    end

    -- 4. Toll-first looters hold fire until refused, timed out, fled, or provoked.
    if isPeacefulTollLooter(observer, target, tgtFid)
        or (not targetIsPlayer and isPeacefulTollLooter(target, observer, obsFid))
    then
        return "standoff_toll", "toll_first_looter"
    end

    -- 5. Respect explicit attackNPCs = false policy unless overridden.
    if not targetIsPlayer
        and opts.ignoreAttackNPCPolicy ~= true
        and type(observer.hostility) == "table"
        and observer.hostility.attackNPCs == false
    then
        return "neutral", "attack_npcs_disabled"
    end

    -- 6. Authoritative faction intent resolver (covers war, self-defense, pacification, parley).
    if targetIsPlayer and ((type(observer.hostility) == "table" and observer.hostility.provokedByPlayer == true)
        or (type(observer.runtime) == "table" and observer.runtime.provokedByPlayer == true))
    then
        return "hostile", "provoked_by_player"
    end
    if PNC.FactionBehavior and type(PNC.FactionBehavior.ResolveIntent) == "function"
        and obsFid
    then
        local intent = PNC.FactionBehavior.ResolveIntent(observer, target, {})
        if intent and intent.attackAllowed == true then
            return "hostile", tostring(intent.reason or "faction_intent_hostile")
        end
        return "neutral", tostring(intent and intent.reason or "faction_intent_nonhostile")
    end

    -- 7. Direct faction war fallback when FactionBehavior isn't loaded.
    if obsFid and tgtFid then
        if factions and type(factions.AreAtWar) == "function"
            and factions.AreAtWar(obsFid, tgtFid) == true
        then
            return "hostile", "factions_at_war"
        end
        return "neutral", "distinct_nonwar_factions"
    end

    -- 8. Unaffiliated player target check.
    if targetIsPlayer then
        if type(observer.hostility) == "table" and observer.hostility.attackPlayers == true then
            return "hostile", "hostility_attack_players"
        end
        return "neutral", "player_nonhostile"
    end

    -- 9. Unaffiliated NPC fallback (only for genuinely non-faction hostile NPCs).
    local hostileClass = PNC.Const and PNC.Const.TACTICAL_CLASS_HOSTILE or "hostile"
    if obsFid and not tgtFid then
        return tacticalClassOf(target) == hostileClass and "hostile" or "neutral", "target_tactical_class"
    end
    if tgtFid and not obsFid then
        return tacticalClassOf(observer) == hostileClass and "hostile" or "neutral", "observer_tactical_class"
    end
    local obsClass = tacticalClassOf(observer)
    local tgtClass = tacticalClassOf(target)
    if obsClass == hostileClass then
        return tgtClass ~= hostileClass and "hostile" or "neutral", "unaffiliated_hostile"
    end
    return tgtClass == hostileClass and "hostile" or "neutral", "unaffiliated_target_hostile"
end

function Policy.CanAttack(observer, target, opts)
    local stance, reason = Policy.EvaluateRelation(observer, target, opts)
    return stance == "hostile", reason
end

---Returns true when faction reconciliation must NOT overwrite an NPC's active
---flee, provoked retaliation, or toll standoff posture.
function Policy.ShouldReconciliationPreserveState(record, now)
    if type(record) ~= "table" then return false end
    now = tonumber(now) or nowMs()
    if type(record.fleeState) == "table" and record.fleeState.active == true then
        return true, "active_flee"
    end
    if type(record.hostility) == "table" and record.hostility.provokedByPlayer == true then
        return true, "provoked_retaliation"
    end
    if type(record.runtime) == "table"
        and (tonumber(record.runtime.factionSelfDefenseUntil) or 0) > now
    then
        return true, "self_defense_active"
    end
    return false, nil
end

---Single unified entry point for damage-driven morale, retaliation, flee, and surrender.
---Called from CombatResolution_NPC (both player and NPC attackers) and PlayerDamage_Application
---when CombatResolution is not in the path.
function Policy.OnDamageEvent(victimRecord, attacker, ctx)
    ctx = type(ctx) == "table" and ctx or {}
    if type(victimRecord) ~= "table" or victimRecord.alive == false then
        return "dead"
    end
    if victimRecord.health and victimRecord.health.state == "incapacitated" then
        return "incapacitated"
    end

    local now = tonumber(ctx.now) or nowMs()
    -- Re-provoking / attacking an NPC permanently revokes any one-shot surrender grace.
    if ctx.attackerKind == "player"
        and PNC.CeasefireService
        and type(PNC.CeasefireService.RevokeCeasefire) == "function"
    then
        local pKey = playerEntityKeyOf(attacker)
            or (ctx.attackerUsername and ("player:" .. tostring(ctx.attackerUsername)))
        if pKey then
            local vFid = factionIDOf(victimRecord)
            if vFid then
                PNC.CeasefireService.RevokeCeasefire(pKey, vFid, "reprovoked_by_player")
            end
            if victimRecord.id then
                PNC.CeasefireService.RevokeCeasefire(pKey, tostring(victimRecord.id), "reprovoked_by_player")
            end
        end
    end
    if PNC.CombatMoraleService
        and type(PNC.CombatMoraleService.OnActorDamaged) == "function"
    then
        return PNC.CombatMoraleService.OnActorDamaged(victimRecord, attacker, {
            now = now,
            attackerKind = ctx.attackerKind,
            attackerUsername = ctx.attackerUsername,
            damage = tonumber(ctx.damage) or 0,
            threatX = ctx.threatX,
            threatY = ctx.threatY,
        }) or "retaliate"
    end

    local selfDefenseUntil = now + 60000
    victimRecord.runtime = victimRecord.runtime or {}
    victimRecord.runtime.factionSelfDefenseUntil = math.max(
        tonumber(victimRecord.runtime.factionSelfDefenseUntil) or 0,
        selfDefenseUntil
    )
    local victimFactionID = factionIDOf(victimRecord)
    if victimFactionID and PNC.SpatialIndex
        and type(PNC.SpatialIndex.QueryNPCs) == "function"
        and tonumber(victimRecord.x) and tonumber(victimRecord.y)
    then
        local nearby = PNC.SpatialIndex.QueryNPCs(victimRecord.x, victimRecord.y, 18)
        for i = 1, #(nearby or {}) do
            local ally = nearby[i]
            if ally and ally.id ~= victimRecord.id and ally.alive ~= false
                and factionIDOf(ally) == victimFactionID
            then
                ally.runtime = ally.runtime or {}
                ally.runtime.factionSelfDefenseUntil = math.max(
                    tonumber(ally.runtime.factionSelfDefenseUntil) or 0,
                    selfDefenseUntil
                )
            end
        end
    end
    return "fallback_retaliate"
end

return Policy
