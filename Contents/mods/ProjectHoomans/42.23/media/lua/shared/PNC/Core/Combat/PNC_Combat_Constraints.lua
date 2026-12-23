--[[
    PNC Combat Action Constraints

    Single reusable O(1) hook governing temporary or conditional combat action
    restrictions against specific targets (e.g., "push_only" for turned-ally
    hesitation, standoff warnings, pacification, or crowd-control stances;
    "non_lethal" for unarmed brawls; "hold_fire" for firearms restraint).

    Evaluated once per combat tick in CombatEngagement.Tick before lethal
    melee/ranged execution. Zero per-tick allocations; Kahlua2-safe.
]]

PNC = PNC or {}
PNC.CombatConstraints = PNC.CombatConstraints or {}
PNC.Combat = PNC.Combat or {}

local Constraints = PNC.CombatConstraints
local Combat = PNC.Combat
local Core = PNC.Core

local MAX_TIMED_CONSTRAINTS = 16
local MAX_RESOLVED_KEYS = 24
local VALID_MODES = {
    push_only = true,
    non_lethal = true,
    hold_fire = true,
}

Constraints.Providers = Constraints.Providers or {}
Constraints.OrderedProviders = Constraints.OrderedProviders or {}

local function nowMs(now)
    if now ~= nil then return tonumber(now) or 0 end
    return Core and type(Core.Now) == "function" and (tonumber(Core.Now()) or 0) or 0
end

local function compareProviders(left, right)
    if left.priority ~= right.priority then
        return left.priority > right.priority
    end
    return tostring(left.id) < tostring(right.id)
end

local function sortList(list, cmp)
    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if util and type(util.sort) == "function" then
        return util.sort(list, cmp)
    end
    if Core and type(Core.Sort) == "function" then
        return Core.Sort(list, cmp)
    end
    local n = #list
    for i = 2, n do
        local cur = list[i]
        local j = i - 1
        while j >= 1 and cmp(cur, list[j]) do
            list[j + 1] = list[j]
            j = j - 1
        end
        list[j + 1] = cur
    end
    return list
end

local function rebuildProviderOrder()
    local ordered = {}
    for _, entry in pairs(Constraints.Providers) do
        ordered[#ordered + 1] = entry
    end
    sortList(ordered, compareProviders)
    Constraints.OrderedProviders = ordered
end

function Constraints.TargetKey(target)
    if type(target) == "string" then
        return target ~= "" and target or nil
    end
    if type(target) ~= "table" then return nil end
    local kind = tostring(target.kind or "")
    local id = target.zombieId or target.id or target.onlineID or target.username or target.actorId
    if kind == "" or id == nil or tostring(id) == "" then return nil end
    return kind .. ":" .. tostring(id)
end

local function markResolved(record, key, now)
    if type(record) ~= "table" or not key or key == "" then return end
    record.runtime = record.runtime or {}
    local resolved = record.runtime.resolvedCombatConstraints
    if type(resolved) ~= "table" then
        resolved = {}
        record.runtime.resolvedCombatConstraints = resolved
    end
    local count = 0
    for _ in pairs(resolved) do count = count + 1 end
    if count >= MAX_RESOLVED_KEYS and resolved[key] == nil then
        for k in pairs(resolved) do
            resolved[k] = nil
            break
        end
    end
    resolved[key] = now
end

function Constraints.WasResolved(record, targetOrKey, now, ttlMs)
    local key = Constraints.TargetKey(targetOrKey)
    if not key or type(record) ~= "table" then return false end
    local resolved = record.runtime and record.runtime.resolvedCombatConstraints or nil
    if type(resolved) ~= "table" or resolved[key] == nil then return false end
    if ttlMs ~= nil and tonumber(ttlMs) and tonumber(ttlMs) > 0 then
        local at = tonumber(resolved[key]) or 0
        local cur = nowMs(now)
        if cur >= at and (cur - at) >= tonumber(ttlMs) then
            resolved[key] = nil
            return false
        end
    end
    return true
end

function Constraints.RegisterProvider(id, priority, evaluator)
    id = tostring(id or "")
    if id == "" or type(evaluator) ~= "function" then
        return false, "invalid_constraint_provider"
    end
    Constraints.Providers[id] = {
        id = id,
        priority = tonumber(priority) or 50,
        evaluate = evaluator,
    }
    rebuildProviderOrder()
    return true
end

function Constraints.UnregisterProvider(id)
    id = tostring(id or "")
    if not Constraints.Providers[id] then return false end
    Constraints.Providers[id] = nil
    rebuildProviderOrder()
    return true
end

function Constraints.SetTargetConstraint(record, targetOrKey, spec, now)
    if type(record) ~= "table" or type(spec) ~= "table" then
        return false, "invalid_constraint_args"
    end
    local key = Constraints.TargetKey(targetOrKey)
    if not key then return false, "invalid_target_key" end
    local mode = tostring(spec.mode or "push_only")
    if not VALID_MODES[mode] then return false, "invalid_constraint_mode" end
    now = nowMs(now)
    local durationMs = tonumber(spec.durationMs)
    local untilAt = tonumber(spec.untilAt)
        or (durationMs ~= nil and (now + math.max(100, durationMs)) or (now + 3000))
    record.runtime = record.runtime or {}
    local map = record.runtime.targetActionConstraints
    if type(map) ~= "table" then
        map = {}
        record.runtime.targetActionConstraints = map
    end
    local count = 0
    for k, entry in pairs(map) do
        if (tonumber(entry and entry.untilAt) or 0) <= now then
            map[k] = nil
        else
            count = count + 1
        end
    end
    if count >= MAX_TIMED_CONSTRAINTS and map[key] == nil then
        for k in pairs(map) do
            map[k] = nil
            break
        end
    end
    map[key] = {
        key = key,
        mode = mode,
        reason = tostring(spec.reason or mode),
        source = tostring(spec.source or "explicit"),
        priority = tonumber(spec.priority) or 80,
        startedAt = now,
        untilAt = untilAt,
        breakOnDamage = spec.breakOnDamage ~= false,
        barkEvent = spec.barkEvent,
        barkContext = spec.barkContext,
        barked = spec.barked == true,
    }
    return true, map[key]
end

function Constraints.ClearTargetConstraint(record, targetOrKey, markAsResolved, now)
    if type(record) ~= "table" then return false end
    local key = Constraints.TargetKey(targetOrKey)
    local rt = record.runtime
    if not rt then return false end
    local map = rt.targetActionConstraints
    local removed = false
    if key and type(map) == "table" and map[key] ~= nil then
        map[key] = nil
        removed = true
    end
    if key and markAsResolved == true then
        markResolved(record, key, nowMs(now))
    end
    if rt.activeCombatConstraint and (not key or rt.activeCombatConstraint.key == key) then
        rt.activeCombatConstraint = nil
        if type(rt.combatProgress) == "table" then
            rt.combatProgress.lastProgressAt = nowMs(now)
            rt.combatProgress.noProgressMs = 0
        end
    end
    return removed
end

function Constraints.BreakOnDamage(record, damageEvent, now)
    if type(record) ~= "table" or type(record.runtime) ~= "table" then
        return false
    end
    local map = record.runtime.targetActionConstraints
    if type(map) ~= "table" then return false end
    now = nowMs(now)
    local kind = damageEvent and tostring(damageEvent.attackerKind or "") or ""
    local attackerId = damageEvent and (
        damageEvent.attackerZombieId
        or damageEvent.attackerZombieID
        or damageEvent.attackerID
        or damageEvent.attackerOnlineID
        or damageEvent.attackerUsername
    ) or nil
    local exactKey = (kind ~= "" and attackerId ~= nil and tostring(attackerId) ~= "")
        and (kind .. ":" .. tostring(attackerId)) or nil
    local broken = false
    for key, entry in pairs(map) do
        if type(entry) == "table" and entry.breakOnDamage == true then
            local matches = (exactKey ~= nil and key == exactKey)
                or (exactKey == nil and kind ~= "" and string.sub(key, 1, #kind + 1) == (kind .. ":"))
            if matches then
                map[key] = nil
                markResolved(record, key, now)
                if record.runtime.activeCombatConstraint
                    and record.runtime.activeCombatConstraint.key == key
                then
                    record.runtime.activeCombatConstraint = nil
                    if type(record.runtime.combatProgress) == "table" then
                        record.runtime.combatProgress.lastProgressAt = now
                        record.runtime.combatProgress.noProgressMs = 0
                    end
                end
                broken = true
            end
        end
    end
    return broken
end

function Constraints.Resolve(record, target, now)
    if type(record) ~= "table" or type(target) ~= "table" then
        return nil
    end
    now = nowMs(now)
    local rt = record.runtime
    if type(rt) ~= "table" then
        rt = {}
        record.runtime = rt
    end
    local key = Constraints.TargetKey(target)
    local best = nil
    local map = rt.targetActionConstraints
    if key and type(map) == "table" then
        local timed = map[key]
        if type(timed) == "table" then
            if now < (tonumber(timed.untilAt) or 0) then
                best = timed
            else
                map[key] = nil
                markResolved(record, key, now)
                if type(rt.combatProgress) == "table" then
                    rt.combatProgress.lastProgressAt = now
                    rt.combatProgress.noProgressMs = 0
                end
            end
        end
    end

    local providers = Constraints.OrderedProviders
    if #providers > 0 then
        local scratch = rt._constraintScratch
        if type(scratch) ~= "table" then
            scratch = {}
            rt._constraintScratch = scratch
        end
        for i = 1, #providers do
            local provider = providers[i]
            if not best or provider.priority > (tonumber(best.priority) or 0) then
                scratch.mode = nil
                scratch.reason = nil
                scratch.source = nil
                scratch.priority = nil
                scratch.durationMs = nil
                scratch.untilAt = nil
                scratch.breakOnDamage = nil
                scratch.barkEvent = nil
                scratch.barkContext = nil
                local res = provider.evaluate(record, target, now, scratch)
                if type(res) == "table" and VALID_MODES[tostring(res.mode or "")] then
                    local resPri = tonumber(res.priority) or provider.priority
                    if not best or resPri > (tonumber(best.priority) or 0) then
                        if key and (tonumber(res.durationMs) or tonumber(res.untilAt)) then
                            local _, stored = Constraints.SetTargetConstraint(record, key, {
                                mode = res.mode,
                                reason = res.reason or provider.id,
                                source = res.source or provider.id,
                                priority = resPri,
                                durationMs = res.durationMs,
                                untilAt = res.untilAt,
                                breakOnDamage = res.breakOnDamage,
                                barkEvent = res.barkEvent,
                                barkContext = res.barkContext,
                            }, now)
                            best = stored or res
                        else
                            res.key = key
                            res.priority = resPri
                            res.source = res.source or provider.id
                            best = res
                        end
                    end
                end
            else
                break
            end
        end
    end

    if best then
        local snap = rt.activeCombatConstraint
        if type(snap) ~= "table" then
            snap = {}
            rt.activeCombatConstraint = snap
        end
        snap.key = best.key or key
        snap.mode = best.mode
        snap.reason = best.reason
        snap.source = best.source
        snap.untilAt = best.untilAt
        snap.remainingMs = best.untilAt and math.max(0, (tonumber(best.untilAt) or 0) - now) or nil
    else
        rt.activeCombatConstraint = nil
    end
    return best
end

-- Built-in provider: Turned-Ally Push-Only Hesitation.
-- When a zombie carries PNC_ReanimatedFrom matching a bonded ally or same-squad
-- member, the NPC enters a bounded push_only hesitation window (2.2-4.8s,
-- scaled by bond strength and bravery, immediately broken if hit/bitten) and
-- emits a one-shot recognition bark via DialogueBeats.OnTurnedAllyHesitation.
local function resolveTurnedAllyBondTier(observer, victimId, modData)
    if type(observer) ~= "table" or not victimId or victimId == "" then
        return nil
    end
    local rels = PNC.Relationships
    if rels and type(rels.GetPair) == "function" then
        local pair = rels.GetPair(observer.id, victimId)
        local kind = pair and tostring(pair.bondClass or pair.kind or pair.tier or "") or ""
        if kind == "family" or kind == "spouse" or kind == "lover" or kind == "friend" then
            return kind == "spouse" and "lover" or kind
        end
    end
    local social = type(observer.social) == "table" and observer.social or nil
    local bonds = social and (social.bonds or social.relationships) or nil
    if type(bonds) == "table" then
        local entry = bonds[victimId] or bonds["npc:" .. victimId]
        if type(entry) == "table" then
            local b = tostring(entry.bondClass or entry.bond or entry.kind or "")
            if b == "family" or b == "spouse" or b == "lover" or b == "friend" then
                return b == "spouse" and "lover" or b
            end
            if (tonumber(entry.approval) or 0) >= 60 or (tonumber(entry.trust) or 0) >= 60 then
                return "friend"
            end
        end
    end
    local obsFaction = observer.factionID
        or (observer.affiliation and observer.affiliation.factionID)
        or (PNC.Factions and type(PNC.Factions.GetFactionID) == "function"
            and PNC.Factions.GetFactionID(observer))
        or nil
    local vicFaction = modData and (modData.PNC_ReanimatedFactionId or modData.factionID) or nil
    if obsFaction and vicFaction and tostring(obsFaction) ~= ""
        and tostring(obsFaction) == tostring(vicFaction)
    then
        return "squad"
    end
    local vicOwner = modData and (modData.PNC_ReanimatedOwnerOnlineID or modData.ownerOnlineID) or nil
    if observer.ownerOnlineID ~= nil and vicOwner ~= nil
        and tonumber(observer.ownerOnlineID) == tonumber(vicOwner)
    then
        return "squad"
    end
    if modData and (modData.PNC_ReanimatedColonyOwned == true or modData.colonyOwned == true)
        and (observer.colonyOwned == true or observer.recruited == true)
    then
        return "squad"
    end
    return nil
end

local function emitTurnedAllyHesitationBark(record, _, target, constraint, now)
    local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
    if beats and type(beats.OnTurnedAllyHesitation) == "function" then
        local ctx = type(constraint) == "table" and constraint.barkContext or nil
        beats.OnTurnedAllyHesitation(record, {
            id = ctx and ctx.victimID or nil,
            name = ctx and ctx.victimName or "them",
            bondTier = ctx and ctx.bondTier or "squad",
            x = target and target.x or record.x,
            y = target and target.y or record.y,
            z = target and target.z or record.z,
        }, now)
    end
end

local function evaluateTurnedAllyHesitation(record, target, now, scratch)
    if type(target) ~= "table" or target.kind ~= "zombie" then
        return nil
    end
    if Constraints.WasResolved(record, target, now, 60000) then
        return nil
    end
    local zombieObj = target.worldObject
    if not zombieObj and target.zombieId and PNC.Perception
        and type(PNC.Perception.FindZombieByID) == "function"
    then
        zombieObj = PNC.Perception.FindZombieByID(target.zombieId)
    end
    local identity = (zombieObj and PNC.BodyLifecycle
        and type(PNC.BodyLifecycle.ResolveReanimatedIdentity) == "function")
        and PNC.BodyLifecycle.ResolveReanimatedIdentity(zombieObj)
        or nil
    local modData = identity or (zombieObj and zombieObj.getModData and zombieObj:getModData() or nil)
    local victimId = identity and identity.id
        or (type(modData) == "table" and modData.PNC_ReanimatedFrom or nil)
    if not victimId or tostring(victimId) == "" then
        return nil
    end
    victimId = tostring(victimId)
    local bondTier = resolveTurnedAllyBondTier(record, victimId, modData)
    if not bondTier then
        return nil
    end
    local baseMs = bondTier == "family" and 4200
        or (bondTier == "lover" and 4200)
        or (bondTier == "friend" and 3200)
        or 2500
    local p = type(record.personality) == "table" and record.personality
        or (type(record.traits) == "table" and record.traits) or nil
    local bravery = tonumber(p and p.bravery) or 0.50
    if bravery > 1 then bravery = bravery / 100 end
    local mult = bravery >= 0.80 and 0.78 or (bravery <= 0.30 and 1.18 or 1.0)
    local durationMs = math.max(2200, math.min(4800, math.floor(baseMs * mult)))
    scratch.mode = "push_only"
    scratch.reason = "turned_ally_hesitation"
    scratch.source = "turned_ally_hesitation"
    scratch.priority = 85
    scratch.durationMs = durationMs
    scratch.breakOnDamage = true
    scratch.barkEvent = emitTurnedAllyHesitationBark
    scratch.barkContext = {
        victimID = victimId,
        victimName = tostring((identity and identity.name) or (type(modData) == "table" and modData.PNC_ReanimatedName) or "them"),
        bondTier = bondTier,
    }
    return scratch
end

-- Built-in provider: Surrender Mercy & Toll Standoff Hold-Fire (priority 95).
-- Ensures any NPC with an already-cached target holds fire immediately if the
-- target enters a surrender mercy window or active toll standoff.
local function evaluateSurrenderOrStandoffHold(record, target, now, scratch)
    if type(target) ~= "table" or target.kind == "zombie" then
        return nil
    end
    if target.kind == "npc" and target.id ~= nil then
        local targetRecord = PNC.Registry and PNC.Registry.Get
            and PNC.Registry.Get(target.id) or nil
        if type(targetRecord) == "table"
            and type(targetRecord.runtime) == "table"
            and (tonumber(targetRecord.runtime.surrenderingUntil) or 0) > now
        then
            scratch.mode = "hold_fire"
            scratch.reason = "target_surrendering"
            scratch.source = "surrender_mercy_hold"
            scratch.priority = 95
            return scratch
        end
        if targetRecord
            and PNC.FactionTolls
            and type(PNC.FactionTolls.IsStandoffActive) == "function"
            and PNC.FactionTolls.IsStandoffActive(record, targetRecord) == true
        then
            scratch.mode = "hold_fire"
            scratch.reason = "active_toll_standoff"
            scratch.source = "surrender_mercy_hold"
            scratch.priority = 95
            return scratch
        end
    elseif target.kind == "player"
        and target.player ~= nil
        and PNC.FactionTolls
        and type(PNC.FactionTolls.IsStandoffActive) == "function"
        and PNC.FactionTolls.IsStandoffActive(record, target.player) == true
    then
        scratch.mode = "hold_fire"
        scratch.reason = "active_toll_standoff"
        scratch.source = "surrender_mercy_hold"
        scratch.priority = 95
        return scratch
    end
    return nil
end

Constraints.RegisterProvider("surrender_mercy_hold", 95, evaluateSurrenderOrStandoffHold)
Constraints.RegisterProvider("turned_ally_hesitation", 85, evaluateTurnedAllyHesitation)

-- Public aliases on PNC.Combat for ergonomic cross-domain adoption.
Combat.SetTargetConstraint = Constraints.SetTargetConstraint
Combat.ClearTargetConstraint = Constraints.ClearTargetConstraint
Combat.ResolveActionConstraint = Constraints.Resolve
Combat.RegisterActionConstraintProvider = Constraints.RegisterProvider
Combat.UnregisterActionConstraintProvider = Constraints.UnregisterProvider
Combat.BreakConstraintOnDamage = Constraints.BreakOnDamage

return Constraints
