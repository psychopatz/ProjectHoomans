if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local Tolls = PNC.FactionTolls
local H = PNC.FactionTollServiceInternal
local E = H.Encounters
local Core, Factions = PNC.Core, PNC.Factions
local PAID_PACIFICATION_HOURS, STANDOFF_REPLY_DELAY_MS, STANDOFF_RESOLVE_DELAY_MS, ENCOUNTER_COOLDOWN_MS =
    24, 2800, 1500, 15000
local nowMs, clamp, pairKey, factionOf, isPlayerOwnedCompanion, demandRoleForTribute, countNearbySquadMembers =
    E.nowMs, E.clamp, E.pairKey, E.factionOf, E.isPlayerOwnedCompanion, E.demandRoleForTribute, E.countNearbySquadMembers

function Tolls.ActivateSquadAggro(leaderRecord, now)
    now = nowMs(now)
    local _, members = countNearbySquadMembers(
        leaderRecord,
        function(r) return Tolls.LooterGroupKey(r, factionOf(r)) end,
        20
    )
    local hostileUntil = now + 60000
    for i = 1, #members do
        local m = members[i]
        m.runtime = m.runtime or {}
        m.runtime.factionSelfDefenseUntil = math.max(
            tonumber(m.runtime.factionSelfDefenseUntil) or 0,
            hostileUntil
        )
        m.isHostile = true
    end
    return #members
end

local function readTrait(record, name, fallback)
    local p = type(record) == "table" and (record.personality or record.traits) or nil
    if type(p) == "table" and p[name] ~= nil then
        return clamp(p[name], 0, 1)
    end
    return fallback
end

local function isRecordArmed(record)
    if type(record) ~= "table" then return false end
    if tostring(record.attackType or "") == tostring(PNC.Const and PNC.Const.ATTACK_TYPE_NONE or "none") then
        return false
    end
    if record.armed == false then return false end
    return true
end

local function faceEachOther(a, b)
    if not PNC.Registry or type(PNC.Registry.GetLiveZombie) ~= "function" then return end
    local ba = a and a.id and PNC.Registry.GetLiveZombie(a.id) or nil
    local bb = b and b.id and PNC.Registry.GetLiveZombie(b.id) or nil
    if ba and bb and ba.faceLocation and bb.getX and bb.getY then
        ba:faceLocation(bb:getX(), bb:getY())
    end
    if bb and ba and bb.faceLocation and ba.getX and ba.getY then
        bb:faceLocation(ba:getX(), ba:getY())
    end
end

local function removeStandoff(key)
    if Tolls.ActiveStandoffs[key] ~= nil then
        Tolls.ActiveStandoffs[key] = nil
        Tolls.ActiveStandoffCount = math.max(0, Tolls.ActiveStandoffCount - 1)
    end
end

local function evaluateEmergentNPCDecision(victim, looterCount, victimCount, tribute)
    local bravery = readTrait(victim, "bravery", 0.5)
    local aggression = readTrait(victim, "aggression", readTrait(victim, "temper", 0.35))
    local greed = readTrait(victim, "greed", readTrait(victim, "selfish", 0.35))
    local armed = isRecordArmed(victim)
    local odds = victimCount / math.max(1, looterCount)
    local cashNeed = tonumber(tribute.cashAmount) or 0
    local cashHave = tonumber(tribute.cashAvailable) or 0
    local hasItem = tribute.itemFullType ~= nil and tribute.itemFullType ~= ""
    local canPay = (cashHave >= cashNeed) and (hasItem or cashNeed > 0)
    local itemPain = clamp((tonumber(tribute.itemValue) or 0) / 100, 0, 0.45)

    local fightScore = (bravery * 0.48)
        + (aggression * 0.22)
        + (greed * itemPain)
        + (armed and 0.25 or -0.35)
        + clamp((odds - 1.0) * 0.40, -0.40, 0.40)

    if fightScore >= 0.62 then
        return "refuse"
    end
    if canPay and (bravery >= 0.20 or odds >= 0.5) and (greed < 0.85 or not armed) then
        return "pay"
    end
    return "flee"
end

local function finalizeStandoff(standoff, now, at)
    local looter = standoff.looter
    local victim = standoff.victim
    local decision = standoff.decision
    local tribute = standoff.tribute
    removeStandoff(standoff.key)
    Tolls.EncounterCooldownByPair[standoff.key] = now + ENCOUNTER_COOLDOWN_MS

    if not looter or looter.alive == false or not victim or victim.alive == false then
        return "standoff_aborted"
    end

    if decision == "pay" then
        local paid = type(H.RemoveNPCTribute) == "function"
            and H.RemoveNPCTribute(victim, tribute.cashAmount, tribute.itemFullType)
            or false
        if paid then
            Tolls.PacifyTargetPair(standoff.looterKey, standoff.victimKey, at, PAID_PACIFICATION_HOURS)
            Tolls.EmitTollConvoBeat(looter, victim, "toll_paid_open", tribute, now)
            local _, looterSquad = countNearbySquadMembers(
                looter,
                function(r) return Tolls.LooterGroupKey(r, factionOf(r)) end,
                16
            )
            Tolls.EmitTollConvoBeat(looter, victim, "toll_gloat_leader", tribute, now)
            if type(looterSquad) == "table" and looterSquad[2] then
                Tolls.EmitTollConvoBeat(looterSquad[2], victim, "toll_gloat_mate", tribute, now)
            end
            return "npc_toll_paid"
        end
        -- Victim couldn't actually hand over the demanded tribute -> looter turns aggro!
        decision = "refuse"
    end

    if decision == "flee" then
        Tolls.EmitTollConvoBeat(looter, victim, "toll_flee_chase_open", tribute, now)
        local _, looterSquad = countNearbySquadMembers(
            looter,
            function(r) return Tolls.LooterGroupKey(r, factionOf(r)) end,
            16
        )
        if type(looterSquad) == "table" and looterSquad[2] then
            Tolls.EmitTollConvoBeat(looterSquad[2], victim, "toll_flee_chase_mate", tribute, now)
        end
        local _, victimMembers = countNearbySquadMembers(victim, Tolls.VictimGroupKey, 16)
        if PNC.BehaviorFlee and type(PNC.BehaviorFlee.StartFlee) == "function" then
            for i = 1, #victimMembers do
                PNC.BehaviorFlee.StartFlee(victimMembers[i], {
                    threatX = looter.x,
                    threatY = looter.y,
                    reason = "looter_toll_flee",
                }, now)
            end
        end
        -- Fleeing without paying turns the looters aggro so they pursue!
        Tolls.ActivateSquadAggro(looter, now)
        local _, victimFactionID = factionOf(victim)
        if standoff.looterFaction and victimFactionID and Factions
            and type(Factions.DeclareWar) == "function"
        then
            Factions.DeclareWar(standoff.looterFaction.id, victimFactionID, {
                worldAgeHours = at,
                reason = "scripted",
                instigatorFactionID = standoff.looterFaction.id,
            })
        end
        return "npc_toll_fled"
    end

    -- Refusal -> looter barks aggro line and both squads enter combat!
    Tolls.EmitTollConvoBeat(looter, victim, "toll_refused_open", tribute, now)
    if PNC.CeasefireService and type(PNC.CeasefireService.RevokeCeasefire) == "function" then
        PNC.CeasefireService.RevokeCeasefire(standoff.victimKey, standoff.looterKey, "toll_refused")
    end
    local _, victimFactionID = factionOf(victim)
    if standoff.looterFaction and victimFactionID and Factions
        and type(Factions.DeclareWar) == "function"
    then
        Factions.DeclareWar(standoff.looterFaction.id, victimFactionID, {
            worldAgeHours = at,
            reason = "scripted",
            instigatorFactionID = standoff.looterFaction.id,
        })
    end
    Tolls.ActivateSquadAggro(looter, now)
    local _, victimMembers = countNearbySquadMembers(victim, Tolls.VictimGroupKey, 16)
    local hostileUntil = now + 60000
    for i = 1, #victimMembers do
        local v = victimMembers[i]
        v.runtime = v.runtime or {}
        v.runtime.factionSelfDefenseUntil = math.max(
            tonumber(v.runtime.factionSelfDefenseUntil) or 0,
            hostileUntil
        )
    end
    return "npc_toll_refused_combat"
end

local function stepStandoff(standoff, now, at)
    local looter = standoff.looter
    local victim = standoff.victim
    if not looter or looter.alive == false or not victim or victim.alive == false then
        removeStandoff(standoff.key)
        return "standoff_aborted"
    end
    if standoff.stage == "DEMANDING" then
        if now < standoff.nextStageAt then return "demanding" end
        local looterCount = countNearbySquadMembers(
            looter,
            function(r) return Tolls.LooterGroupKey(r, factionOf(r)) end,
            16
        )
        local victimCount = countNearbySquadMembers(victim, Tolls.VictimGroupKey, 16)
        standoff.decision = standoff.forcedDecision
            or evaluateEmergentNPCDecision(victim, looterCount, victimCount, standoff.tribute)
        local replyRole = standoff.decision == "pay" and "toll_paid_reply"
            or (standoff.decision == "flee" and "toll_flee_reply" or "toll_refused_reply")
        Tolls.EmitTollConvoBeat(victim, looter, replyRole, standoff.tribute, now)
        if standoff.decision == "flee" then
            -- Victim bolts immediately after speaking; looter chases!
            return finalizeStandoff(standoff, now, at)
        end
        standoff.stage = "RESPONDING"
        standoff.nextStageAt = now + STANDOFF_RESOLVE_DELAY_MS
        return "responding"
    end
    if standoff.stage == "RESPONDING" then
        if now < standoff.nextStageAt then return "responding" end
        return finalizeStandoff(standoff, now, at)
    end
    removeStandoff(standoff.key)
    return "standoff_closed"
end

---O(active) pump for in-progress AI-vs-AI looter hold-up standoffs.
function Tolls.PumpActiveStandoffs(now, at)
    if Tolls.ActiveStandoffCount <= 0 then return 0 end
    now = nowMs(now)
    at = tonumber(at) or H.WorldAgeHours()
    local list = {}
    for _, standoff in pairs(Tolls.ActiveStandoffs) do
        list[#list + 1] = standoff
    end
    local stepped = 0
    for i = 1, #list do
        if Tolls.ActiveStandoffs[list[i].key] == list[i] then
            stepStandoff(list[i], now, at)
            stepped = stepped + 1
        end
    end
    return stepped
end

---Starts a staged `Dialogue` hold-up standoff between a looter squad and a
---neutral NPC/team. Pass `opts.immediate = true` to step straight to outcome.
function Tolls.ResolveNPCTollEncounter(looterRecord, looterFaction, victimRecord, opts)
    opts = type(opts) == "table" and opts or {}
    if not Tolls.IsLooterRecord(looterRecord) then
        return false, "not_looter"
    end
    if type(victimRecord) ~= "table" or victimRecord.alive == false then
        return false, "victim_invalid"
    end
    if victimRecord.health and victimRecord.health.state == "incapacitated" then
        return false, "victim_incapacitated"
    end
    if isPlayerOwnedCompanion(victimRecord) then
        return false, "victim_is_player_companion"
    end
    if Tolls.IsLooterRecord(victimRecord) then
        return false, "victim_is_looter"
    end

    local now = nowMs(opts.now)
    local at = tonumber(opts.worldAgeHours) or H.WorldAgeHours()
    local lKey = Tolls.LooterGroupKey(looterRecord, looterFaction)
    local vKey = Tolls.VictimGroupKey(victimRecord)
    if lKey == vKey then return false, "same_group" end

    local key = pairKey(lKey, vKey)
    if Tolls.ActiveStandoffs[key] then
        return false, "standoff_already_active"
    end
    if Tolls.IsTargetPacified(lKey, vKey, at) then
        return false, "already_pacified"
    end
    if (tonumber(Tolls.EncounterCooldownByPair[key]) or 0) > now then
        return false, "encounter_cooldown"
    end

    local _, victimFactionID = factionOf(victimRecord)
    if looterFaction and victimFactionID and Factions then
        if Factions.AreAtWar and Factions.AreAtWar(looterFaction.id, victimFactionID) then
            return false, "already_at_war"
        end
        if Factions.AreAllied and Factions.AreAllied(looterFaction.id, victimFactionID) then
            return false, "allied"
        end
    end

    local looterCount = countNearbySquadMembers(
        looterRecord,
        function(r) return Tolls.LooterGroupKey(r, factionOf(r)) end,
        16
    )
    local baseAmount = tonumber(opts.amount) or math.max(10, math.min(40, 8 + looterCount * 3))
    local tribute = type(H.InspectTargetTribute) == "function"
        and H.InspectTargetTribute(victimRecord, baseAmount, opts)
        or { mode = "cash_only", cashAmount = baseAmount, cashAvailable = tonumber(victimRecord.cash) or 0 }

    local standoff = {
        key = key,
        looterKey = lKey,
        victimKey = vKey,
        looter = looterRecord,
        looterFaction = looterFaction,
        victim = victimRecord,
        tribute = tribute,
        forcedDecision = opts.forcedDecision,
        stage = "DEMANDING",
        startedAt = now,
        nextStageAt = now + STANDOFF_REPLY_DELAY_MS,
    }
    Tolls.ActiveStandoffs[key] = standoff
    Tolls.ActiveStandoffCount = Tolls.ActiveStandoffCount + 1

    faceEachOther(looterRecord, victimRecord)
    Tolls.EmitTollConvoBeat(looterRecord, victimRecord, demandRoleForTribute(tribute), tribute, now)

    if opts.immediate == true then
        local r1 = stepStandoff(standoff, now + STANDOFF_REPLY_DELAY_MS + 1, at)
        if r1 == "responding" then
            local r2 = stepStandoff(standoff, now + STANDOFF_REPLY_DELAY_MS + STANDOFF_RESOLVE_DELAY_MS + 2, at)
            return true, r2, { tribute = tribute, looterKey = lKey, victimKey = vKey }
        end
        return true, r1, { tribute = tribute, looterKey = lKey, victimKey = vKey }
    end

    return true, "standoff_started", {
        standoff = standoff,
        tribute = tribute,
        looterKey = lKey,
        victimKey = vKey,
    }
end


E.countNearbySquadMembers = countNearbySquadMembers
