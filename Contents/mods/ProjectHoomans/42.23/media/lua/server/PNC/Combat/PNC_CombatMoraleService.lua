-- Event-driven NPC Retaliation, Combat Morale Break & Last-Man-Standing Surrender.
--
-- Replaces unconditional fight-to-the-death retaliation with personality-,
-- health-, weapon-, and odds-aware reactions:
--   * Brave / armed NPCs retaliate and rally nearby allies.
--   * Unarmed / cowardly / critically wounded / outnumbered NPCs break morale
--     and flee via PNC.BehaviorFlee.StartFlee (which also triggers emergent
--     downed-teammate rescue in PNC.CarryService.FleeRescue).
--   * Last surviving human squad members facing human opponents can trigger
--     PNC.CeasefireService.CheckLastManStandingSurrender.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

PNC = PNC or {}
PNC.CombatMoraleService = PNC.CombatMoraleService or {}

local Morale = PNC.CombatMoraleService
local Core = PNC.Core
local Factions = PNC.Factions

local SELF_DEFENSE_DURATION_MS = 60000
local ALLY_REACT_RADIUS = 18
local ALLY_REACT_RADIUS_SQ = ALLY_REACT_RADIUS * ALLY_REACT_RADIUS

local function nowMs(at)
    if at ~= nil then return tonumber(at) or 0 end
    return Core and Core.Now and tonumber(Core.Now()) or 0
end

local function clamp(value, low, high)
    value = tonumber(value) or 0
    if value < low then return low end
    if value > high then return high end
    return value
end

local function readBravery(record)
    local p = type(record) == "table" and (record.personality or record.traits) or nil
    if type(p) == "table" and p.bravery ~= nil then
        return clamp(p.bravery, 0, 1)
    end
    return 0.5
end

local function readPanic(record, fallback)
    local e = type(record) == "table" and (record.emotions or (record.runtime and record.runtime.emotions)) or nil
    if type(e) == "table" and e.panic ~= nil then
        local v = tonumber(e.panic) or 0
        if v > 1 then v = v / 100 end
        return clamp(v, 0, 1)
    end
    return tonumber(fallback) or 0.15
end

local function readHpRatio(record)
    local h = type(record) == "table" and record.health or nil
    if type(h) ~= "table" then return 1.0 end
    local cur = tonumber(h.current)
    local max = tonumber(h.max) or 100
    if cur == nil or max <= 0 then return 1.0 end
    return clamp(cur / max, 0, 1)
end

local function isRecordArmed(record)
    if type(record) ~= "table" then return false end
    local noneType = tostring(PNC.Const and PNC.Const.ATTACK_TYPE_NONE or "none")
    if tostring(record.attackType or "") == noneType then return false end
    if record.armed == false then return false end
    if record.equippedWeapon or record.primaryWeapon then return true end
    local inv = record.inventory
    if type(inv) == "table" and inv.hasWeapon == false then return false end
    return true
end

local function isPlayerCompanion(record)
    if type(record) ~= "table" then return false end
    return record.recruited == true
        or (record.ownerUsername ~= nil and tostring(record.ownerUsername) ~= "")
        or (record.ownerOnlineID ~= nil)
end

local function squadKeyOf(record)
    if type(record) ~= "table" then return nil end
    local fid = Factions and Factions.GetFactionID and Factions.GetFactionID(record)
        or record.factionID or record.factionId
    if fid and tostring(fid) ~= "" then return "faction:" .. tostring(fid) end
    if record.abstractGroupId and tostring(record.abstractGroupId) ~= "" then
        return "group:" .. tostring(record.abstractGroupId)
    end
    return nil
end

local function collectNearbyStandingAllies(originRecord)
    local allies = {}
    local key = squadKeyOf(originRecord)
    if not key then return allies end
    local ox = tonumber(originRecord.x)
    local oy = tonumber(originRecord.y)
    local oz = tonumber(originRecord.z) or 0
    if not ox or not oy then return allies end

    local nearby
    if PNC.SpatialIndex and type(PNC.SpatialIndex.QueryNPCs) == "function" then
        nearby = PNC.SpatialIndex.QueryNPCs(ox, oy, ALLY_REACT_RADIUS) or {}
    else
        nearby = {}
        for _, rec in pairs(PNC.Registry and PNC.Registry.Data or {}) do
            if type(rec) == "table" and rec.alive ~= false then
                nearby[#nearby + 1] = rec
            end
        end
    end

    for i = 1, #nearby do
        local rec = nearby[i]
        if rec and rec.id ~= originRecord.id
            and rec.alive ~= false
            and (not rec.health or rec.health.state ~= "incapacitated")
            and math.abs((tonumber(rec.z) or 0) - oz) < 1
            and squadKeyOf(rec) == key
        then
            local dx = (tonumber(rec.x) or 0) - ox
            local dy = (tonumber(rec.y) or 0) - oy
            if dx * dx + dy * dy <= ALLY_REACT_RADIUS_SQ then
                allies[#allies + 1] = rec
            end
        end
    end
    return allies
end

local function buildOpponentRef(attacker, opts)
    opts = type(opts) == "table" and opts or {}
    if type(attacker) == "table" then
        if attacker.isPlayer == true or attacker.getUsername or attacker.getOnlineID then
            local uname = attacker.getUsername and attacker:getUsername() or attacker.username
            return {
                isPlayer = true,
                key = uname and ("player:" .. tostring(uname)) or tostring(attacker.key or "player"),
                id = uname or attacker.id or "player",
                x = attacker.getX and tonumber(attacker:getX()) or tonumber(attacker.x),
                y = attacker.getY and tonumber(attacker:getY()) or tonumber(attacker.y),
                actor = attacker,
            }
        end
        if attacker.id ~= nil then
            return {
                isPlayer = false,
                id = attacker.id,
                factionID = attacker.factionID or attacker.factionId,
                x = tonumber(attacker.x),
                y = tonumber(attacker.y),
                actor = attacker,
            }
        end
    elseif attacker ~= nil then
        -- Java IsoPlayer userdata
        local uname = attacker.getUsername and attacker:getUsername() or nil
        return {
            isPlayer = true,
            key = uname and ("player:" .. tostring(uname)) or "player",
            id = uname or "player",
            x = attacker.getX and tonumber(attacker:getX()) or tonumber(opts.threatX),
            y = attacker.getY and tonumber(attacker:getY()) or tonumber(opts.threatY),
            actor = attacker,
        }
    end
    if opts.attackerKind == "player" then
        return {
            isPlayer = true,
            key = opts.attackerUsername and ("player:" .. tostring(opts.attackerUsername)) or "player",
            id = opts.attackerUsername or "player",
            x = tonumber(opts.threatX),
            y = tonumber(opts.threatY),
        }
    end
    return nil
end

---Evaluates whether an NPC should retaliate or break morale and flee.
function Morale.EvaluateFightOrFlee(record, ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local bravery = readBravery(record)
    local hpRatio = tonumber(ctx.hpRatio) or readHpRatio(record)
    local armed = ctx.armed ~= nil and ctx.armed == true or isRecordArmed(record)
    local allyCount = math.max(1, tonumber(ctx.allyCount) or 1)
    local threatCount = math.max(1, tonumber(ctx.threatCount) or 1)
    local panic = tonumber(ctx.panic) or readPanic(record, 0.15)

    -- Critically wounded NPCs break morale unless exceptionally brave.
    if hpRatio <= 0.30 and bravery < 0.85 then
        return "flee", -0.5
    end
    -- Unarmed civilians flee unless very brave.
    if not armed and bravery < 0.70 then
        return "flee", -0.35
    end

    local oddsTerm = clamp(((allyCount / threatCount) - 1.0) * 0.35, -0.35, 0.30)
    local hpTerm = clamp((hpRatio - 0.50) * 0.85, -0.40, 0.35)
    local resolve = (bravery * 0.50)
        + (armed and 0.25 or -0.35)
        + hpTerm
        + oddsTerm
        - (panic * 0.30)

    if resolve < 0.36 then
        return "flee", resolve
    end
    return "retaliate", resolve
end

local function applyRetaliationWindow(record, now)
    record.runtime = record.runtime or {}
    record.runtime.factionSelfDefenseUntil = math.max(
        tonumber(record.runtime.factionSelfDefenseUntil) or 0,
        now + SELF_DEFENSE_DURATION_MS
    )
end

local function startMoraleFlee(record, threatX, threatY, reason, now)
    if PNC.BehaviorFlee and type(PNC.BehaviorFlee.StartFlee) == "function" then
        return PNC.BehaviorFlee.StartFlee(record, {
            threatX = threatX or record.x,
            threatY = threatY or record.y,
            reason = reason or "morale_break",
        }, now)
    end
    return false
end

---Event-driven handler when an NPC takes damage from a player or another NPC.
---Decides retaliate vs. flee vs. last-man-standing surrender for the victim
---and evaluates nearby squadmates individually.
function Morale.OnActorDamaged(victimRecord, attacker, opts)
    opts = type(opts) == "table" and opts or {}
    if type(victimRecord) ~= "table" or victimRecord.alive == false then
        return "dead"
    end
    if victimRecord.health and victimRecord.health.state == "incapacitated" then
        return "incapacitated"
    end

    local now = nowMs(opts.now)
    local hpRatio = readHpRatio(victimRecord)
    victimRecord.runtime = victimRecord.runtime or {}
    local alreadyFleeing = type(victimRecord.fleeState) == "table" and victimRecord.fleeState.active == true
    local lastEvalAt = tonumber(victimRecord.runtime._lastMoraleEvalAt) or 0
    -- Throttle rapid multi-hit bursts (shotgun pellets / fast melee) to avoid
    -- repeated spatial ally fan-outs in the same second unless critically low HP.
    if alreadyFleeing and hpRatio > 0.45 and (now - lastEvalAt) < 1500 then
        return "flee", { retaliate = 0, flee = 0 }
    end
    if not alreadyFleeing and hpRatio > 0.45 and lastEvalAt > 0 and (now - lastEvalAt) < 750 then
        applyRetaliationWindow(victimRecord, now)
        return "retaliate", { retaliate = 0, flee = 0 }
    end
    victimRecord.runtime._lastMoraleEvalAt = now

    local oppRef = buildOpponentRef(attacker, opts)
    local threatX = (oppRef and oppRef.x) or tonumber(opts.threatX) or tonumber(victimRecord.x) or 0
    local threatY = (oppRef and oppRef.y) or tonumber(opts.threatY) or tonumber(victimRecord.y) or 0
    local allies = collectNearbyStandingAllies(victimRecord)
    local aliveSquadmates = 1 + #allies

    local victimOutcome = "retaliate"
    local isCompanion = isPlayerCompanion(victimRecord)

    -- 1. Last-man-standing surrender (human opponent only, never player companion).
    if not isCompanion
        and oppRef ~= nil
        and aliveSquadmates <= 1
        and hpRatio <= 0.45
        and PNC.CeasefireService
        and type(PNC.CeasefireService.CheckLastManStandingSurrender) == "function"
    then
        local ok, status = PNC.CeasefireService.CheckLastManStandingSurrender(
            victimRecord,
            aliveSquadmates,
            { oppRef },
            { now = now, autoResolve = opts.autoResolve, roll = opts.roll }
        )
        if ok then
            victimOutcome = "surrender:" .. tostring(status)
        end
    end

    -- 2. Fight vs. Flee evaluation for the damaged victim.
    if victimOutcome == "retaliate" then
        local action = isCompanion and "retaliate" or Morale.EvaluateFightOrFlee(victimRecord, {
            hpRatio = hpRatio,
            allyCount = aliveSquadmates,
            threatCount = tonumber(opts.threatCount) or 1,
            panic = opts.panic,
        })
        if action == "flee" then
            startMoraleFlee(victimRecord, threatX, threatY, "morale_break", now)
            victimOutcome = "flee"
        else
            applyRetaliationWindow(victimRecord, now)
            victimOutcome = "retaliate"
        end
    end

    -- 3. Nearby same-faction/group allies each evaluate fight vs. flee.
    local allyReactions = { retaliate = 0, flee = 0 }
    for i = 1, #allies do
        local ally = allies[i]
        local allyAlreadyFleeing = type(ally.fleeState) == "table" and ally.fleeState.active == true
        if allyAlreadyFleeing then
            allyReactions.flee = allyReactions.flee + 1
        else
            local allyAction = isPlayerCompanion(ally) and "retaliate"
                or Morale.EvaluateFightOrFlee(ally, {
                    allyCount = aliveSquadmates,
                    threatCount = tonumber(opts.threatCount) or 1,
                    panic = opts.panic,
                })
            if allyAction == "flee" then
                startMoraleFlee(ally, threatX, threatY, "ally_attacked_morale_break", now)
                allyReactions.flee = allyReactions.flee + 1
            else
                applyRetaliationWindow(ally, now)
                allyReactions.retaliate = allyReactions.retaliate + 1
            end
        end
    end

    return victimOutcome, allyReactions
end

---Event-driven handler when a squadmate goes down (incapacitated or killed).
---Evaluates morale shock & last-man-standing surrender on surviving allies.
function Morale.OnAllyDowned(downedRecord, reason, opts)
    opts = type(opts) == "table" and opts or {}
    if type(downedRecord) ~= "table" then return 0 end
    local now = nowMs(opts.now)
    local oppRef = buildOpponentRef(opts.attacker, opts)
    local standingAllies = collectNearbyStandingAllies(downedRecord)

    -- If this NPC was incapacitated (not killed) and has NO standing squadmates left
    -- against a human opponent, let them plead for mercy from the ground!
    if #standingAllies == 0 then
        if reason ~= "killed"
            and downedRecord.alive ~= false
            and oppRef ~= nil
            and not isPlayerCompanion(downedRecord)
            and PNC.CeasefireService
            and type(PNC.CeasefireService.CheckLastManStandingSurrender) == "function"
        then
            local ok = PNC.CeasefireService.CheckLastManStandingSurrender(
                downedRecord,
                1,
                { oppRef },
                { now = now, autoResolve = opts.autoResolve, roll = opts.roll }
            )
            if ok then return 1 end
        end
        return 0
    end

    local threatX = (oppRef and oppRef.x) or tonumber(opts.threatX) or tonumber(downedRecord.x) or 0
    local threatY = (oppRef and oppRef.y) or tonumber(opts.threatY) or tonumber(downedRecord.y) or 0

    -- Last surviving squadmate against a human opponent checks surrender.
    if #standingAllies == 1
        and oppRef ~= nil
        and not isPlayerCompanion(standingAllies[1])
        and PNC.CeasefireService
        and type(PNC.CeasefireService.CheckLastManStandingSurrender) == "function"
    then
        local lastMan = standingAllies[1]
        if readHpRatio(lastMan) <= 0.75 or readBravery(lastMan) < 0.75 then
            local ok = PNC.CeasefireService.CheckLastManStandingSurrender(
                lastMan,
                1,
                { oppRef },
                { now = now, autoResolve = opts.autoResolve, roll = opts.roll }
            )
            if ok then return 1 end
        end
    end

    local fledCount = 0
    for i = 1, #standingAllies do
        local ally = standingAllies[i]
        if not isPlayerCompanion(ally) then
            local action = Morale.EvaluateFightOrFlee(ally, {
                allyCount = #standingAllies,
                threatCount = math.max(1, tonumber(opts.threatCount) or 2),
                panic = math.max(readPanic(ally, 0.25), 0.55),
            })
            if action == "flee" then
                startMoraleFlee(ally, threatX, threatY, "squadmate_downed", now)
                fledCount = fledCount + 1
            end
        end
    end
    if fledCount > 0 and reason ~= "killed" and downedRecord.alive ~= false
        and PNC.BehaviorFlee and type(PNC.BehaviorFlee.EmitFleeBeat) == "function"
    then
        PNC.BehaviorFlee.EmitFleeBeat(downedRecord, "flee_grounded_open", nil, now)
    end
    return fledCount
end

---Event-driven handler when an NPC takes a zombie wound/bite or swarm shock.
---Player companions stay loyal to orders (never desert/flee) and express shock
---through defensive caution; non-companion NPCs (neutrals/raiders/AI factions)
---evaluate fight vs. morale-break flee (which enables CarryService.FleeRescue).
function Morale.OnZombieDamaged(victimRecord, opts)
    opts = type(opts) == "table" and opts or {}
    if type(victimRecord) ~= "table" or victimRecord.alive == false then
        return "dead"
    end
    if victimRecord.health and victimRecord.health.state == "incapacitated" then
        return "incapacitated"
    end
    local now = nowMs(opts.now)
    victimRecord.runtime = victimRecord.runtime or {}
    local hpRatio = readHpRatio(victimRecord)
    local isBite = tostring(opts.woundType or "") == "bite"

    -- Player companions never break orders to abandon the player.
    if isPlayerCompanion(victimRecord) then
        if hpRatio <= 0.40 or isBite then
            victimRecord.runtime.combatStyle = nil
        end
        return "loyal_cautious"
    end

    local alreadyFleeing = type(victimRecord.fleeState) == "table"
        and victimRecord.fleeState.active == true
    local lastEvalAt = tonumber(victimRecord.runtime._lastZombieMoraleEvalAt) or 0
    if alreadyFleeing and (now - lastEvalAt) < 1500 then
        return "flee"
    end
    if not alreadyFleeing and not isBite and hpRatio > 0.45 and (now - lastEvalAt) < 1200 then
        return "retaliate"
    end
    victimRecord.runtime._lastZombieMoraleEvalAt = now

    local report = victimRecord.runtime.combatThreatAssessment
    local threatCount = tonumber(opts.threatCount)
        or math.max(
            1,
            tonumber(report and report.hordeCount) or 0,
            tonumber(report and report.pressureCount) or 0
        )
    local allies = collectNearbyStandingAllies(victimRecord)
    local aliveSquadmates = 1 + #allies
    local panic = tonumber(opts.panic) or readPanic(victimRecord, isBite and 0.65 or 0.30)
    if isBite then
        panic = math.max(panic, 0.65)
    end

    local action = Morale.EvaluateFightOrFlee(victimRecord, {
        hpRatio = hpRatio,
        allyCount = aliveSquadmates,
        threatCount = threatCount,
        panic = panic,
    })
    if action == "flee" then
        local tx = tonumber(opts.threatX) or tonumber(victimRecord.x) or 0
        local ty = tonumber(opts.threatY) or tonumber(victimRecord.y) or 0
        startMoraleFlee(
            victimRecord,
            tx,
            ty,
            isBite and "zombie_bite_morale_break" or "zombie_horde_morale_break",
            now
        )
        return "flee"
    end
    return "retaliate"
end

return Morale
