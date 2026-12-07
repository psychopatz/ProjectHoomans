-- Target-agnostic mobile & NPC-vs-NPC looter hold-up encounters.
--
-- Extends PNC.FactionTolls beyond static settled communities + players so that:
--   1. Mobile looter groups (archetypeID == "looter" / groupType == "LOOTER")
--      demand money/tribute on sight before attacking (never shoot-on-sight).
--   2. Neutral NPCs that turned hostile (provokedByPlayer / self-defense) are
--      strictly excluded — extortion is exclusively a looter modus operandi.
--   3. Both players AND neutral NPCs/teams receive looter hold-up demands,
--      resolving via personality + combat odds + wealth (pay / flee / fight)
--      with spoken dialogue beats for nearby witnesses.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

PNC = PNC or {}
PNC.FactionTolls = PNC.FactionTolls or {}
PNC.FactionTollServiceInternal = PNC.FactionTollServiceInternal or {}

local Tolls = PNC.FactionTolls
local H = PNC.FactionTollServiceInternal
local Core = PNC.Core
local Factions = PNC.Factions

local MOBILE_TOLL_RANGE = 14
local MOBILE_TOLL_RANGE_SQ = MOBILE_TOLL_RANGE * MOBILE_TOLL_RANGE
local ENCOUNTER_COOLDOWN_MS = 15000
local PAID_PACIFICATION_HOURS = 24
local MAX_LIVE_LOOTER_SCANS = 16
local MAX_NEARBY_VICTIMS = 12

Tolls.NPCPacifiedByPair = Tolls.NPCPacifiedByPair or {}
Tolls.EncounterCooldownByPair = Tolls.EncounterCooldownByPair or {}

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

local function pairKey(looterGroupKey, victimGroupKey)
    return tostring(looterGroupKey or "") .. "|" .. tostring(victimGroupKey or "")
end

local function factionOf(record)
    if type(record) ~= "table" or not Factions then return nil, nil end
    local fid = Factions.GetFactionID and Factions.GetFactionID(record)
        or record.factionID or record.factionId
        or (record.affiliation and (record.affiliation.factionID or record.affiliation.factionId))
    if not fid or tostring(fid) == "" then return nil, nil end
    fid = tostring(fid)
    local fac = Factions.Registry and Factions.Registry.byID
        and Factions.Registry.byID[fid] or nil
    return fac, fid
end

---Returns true ONLY for genuine looters (looter archetype faction or mobile
---LOOTER group), never for neutral NPCs that turned hostile via provocation.
function Tolls.IsLooterRecord(record)
    if type(record) ~= "table" or record.alive == false then return false end
    local fac = factionOf(record)
    if fac then
        if fac.archetypeID ~= "looter" then return false end
        if type(fac.tags) == "table" and fac.tags.noToll == true then
            return false
        end
        return true
    end
    if record.abstractGroupId and PNC.AbstractGroups
        and type(PNC.AbstractGroups.Get) == "function"
    then
        local grp = PNC.AbstractGroups.Get(record.abstractGroupId)
        if type(grp) == "table" and tostring(grp.groupType or "") == "LOOTER" then
            return true
        end
    end
    return false
end

function Tolls.LooterGroupKey(record, faction)
    if faction and faction.id then return "faction:" .. tostring(faction.id) end
    if record and record.abstractGroupId then
        return "group:" .. tostring(record.abstractGroupId)
    end
    return record and ("npc:" .. tostring(record.id)) or nil
end

function Tolls.VictimGroupKey(record)
    if type(record) ~= "table" then return nil end
    local _, fid = factionOf(record)
    if fid then return "faction:" .. fid end
    if record.abstractGroupId then
        return "group:" .. tostring(record.abstractGroupId)
    end
    return "npc:" .. tostring(record.id)
end

function Tolls.IsTargetPacified(looterKey, victimKey, at)
    if not looterKey or not victimKey then return false end
    at = tonumber(at) or H.WorldAgeHours()
    local untilHours = tonumber(Tolls.NPCPacifiedByPair[pairKey(looterKey, victimKey)]) or 0
    return untilHours > at
end

function Tolls.PacifyTargetPair(looterKey, victimKey, at, durationHours)
    if not looterKey or not victimKey then return false end
    at = tonumber(at) or H.WorldAgeHours()
    local dur = tonumber(durationHours) or PAID_PACIFICATION_HOURS
    Tolls.NPCPacifiedByPair[pairKey(looterKey, victimKey)] = at + dur
    return true
end

local function emitTollBeat(speaker, partner, role, now)
    local Beats = PNC.Semantics and PNC.Semantics.DialogueBeats or nil
    if Beats and type(Beats.Emit) == "function" then
        Beats.Emit("combat.looter_toll", {
            anchor = speaker,
            speaker = speaker,
            partner = partner,
            role = role,
            poolID = "semantic.combat.looter_toll",
            allowInCombat = false,
        }, now)
    end
end

local function countNearbySquadMembers(originRecord, groupKeyFn, radius)
    local rx = tonumber(originRecord and originRecord.x)
    local ry = tonumber(originRecord and originRecord.y)
    local rz = tonumber(originRecord and originRecord.z) or 0
    if not rx or not ry then return 1, { originRecord } end
    local myKey = groupKeyFn(originRecord)
    local nearby
    if PNC.SpatialIndex and type(PNC.SpatialIndex.QueryNPCs) == "function" then
        nearby = PNC.SpatialIndex.QueryNPCs(rx, ry, radius or 16) or {}
    else
        nearby = {}
        for _, rec in pairs(PNC.Registry and PNC.Registry.Data or {}) do
            if type(rec) == "table" and rec.alive ~= false then
                nearby[#nearby + 1] = rec
            end
        end
    end
    local members = { originRecord }
    local seen = { [tostring(originRecord.id)] = true }
    local rSq = (radius or 16) * (radius or 16)
    for i = 1, #nearby do
        local rec = nearby[i]
        if rec and rec.alive ~= false
            and not seen[tostring(rec.id)]
            and (not rec.health or rec.health.state ~= "incapacitated")
            and math.abs((tonumber(rec.z) or 0) - rz) < 1
            and groupKeyFn(rec) == myKey
        then
            local dx = (tonumber(rec.x) or 0) - rx
            local dy = (tonumber(rec.y) or 0) - ry
            if dx * dx + dy * dy <= rSq then
                seen[tostring(rec.id)] = true
                members[#members + 1] = rec
            end
        end
    end
    return #members, members
end

local function readBravery(record)
    local p = type(record) == "table" and (record.personality or record.traits) or nil
    if type(p) == "table" and p.bravery ~= nil then
        return clamp(p.bravery, 0, 1)
    end
    return 0.5
end

local function isRecordArmed(record)
    if type(record) ~= "table" then return false end
    if tostring(record.attackType or "") == tostring(PNC.Const and PNC.Const.ATTACK_TYPE_NONE or "none") then
        return false
    end
    if record.equippedWeapon or record.primaryWeapon then return true end
    local inv = record.inventory
    if type(inv) == "table" and (inv.hasWeapon == true or inv.weapon ~= nil) then
        return true
    end
    return record.armed ~= false
end

local function readNPCWealth(record)
    if type(record) ~= "table" then return 0 end
    if tonumber(record.cash) ~= nil then
        return math.max(0, math.floor(tonumber(record.cash) or 0))
    end
    if type(record.inventory) == "table" and tonumber(record.inventory.cash) ~= nil then
        return math.max(0, math.floor(tonumber(record.inventory.cash) or 0))
    end
    return 0
end

local function deductNPCWealth(record, amount)
    amount = math.max(0, math.floor(tonumber(amount) or 0))
    if amount <= 0 then return true end
    if tonumber(record.cash) ~= nil then
        if record.cash < amount then return false end
        record.cash = record.cash - amount
        return true
    end
    if type(record.inventory) == "table" and tonumber(record.inventory.cash) ~= nil then
        if record.inventory.cash < amount then return false end
        record.inventory.cash = record.inventory.cash - amount
        return true
    end
    return false
end

---Target-agnostic AI-vs-AI looter toll resolution.
---Victim leader evaluates bravery, combat odds, and wealth -> pay | flee | refuse.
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
    if Tolls.IsLooterRecord(victimRecord) then
        return false, "victim_is_looter"
    end

    local now = nowMs(opts.now)
    local at = tonumber(opts.worldAgeHours) or H.WorldAgeHours()
    local lKey = Tolls.LooterGroupKey(looterRecord, looterFaction)
    local vKey = Tolls.VictimGroupKey(victimRecord)
    if lKey == vKey then return false, "same_group" end

    if Tolls.IsTargetPacified(lKey, vKey, at) then
        return false, "already_pacified"
    end
    local cdKey = pairKey(lKey, vKey)
    if (tonumber(Tolls.EncounterCooldownByPair[cdKey]) or 0) > now then
        return false, "encounter_cooldown"
    end

    local victimFaction, victimFactionID = factionOf(victimRecord)
    if looterFaction and victimFactionID and Factions then
        if Factions.AreAtWar and Factions.AreAtWar(looterFaction.id, victimFactionID) then
            return false, "already_at_war"
        end
        if Factions.AreAllied and Factions.AreAllied(looterFaction.id, victimFactionID) then
            return false, "allied"
        end
    end

    local looterCount, looterMembers = countNearbySquadMembers(
        looterRecord,
        function(r) return Tolls.LooterGroupKey(r, factionOf(r)) end,
        16
    )
    local victimCount, victimMembers = countNearbySquadMembers(
        victimRecord,
        Tolls.VictimGroupKey,
        16
    )
    local demandAmount = tonumber(opts.amount)
        or math.max(10, math.min(40, 8 + looterCount * 3))
    local bravery = readBravery(victimRecord)
    local armed = isRecordArmed(victimRecord)
    local wealth = readNPCWealth(victimRecord)
    local canPay = wealth >= demandAmount
    local odds = victimCount / math.max(1, looterCount)

    -- Emit looter hold-up demand beat first so nearby players witness it.
    emitTollBeat(looterRecord, victimRecord, "looter_toll_demand", now)

    local decision = opts.forcedDecision
    if not decision then
        local fightScore = (bravery * 0.55)
            + (armed and 0.25 or -0.35)
            + clamp((odds - 1.0) * 0.45, -0.45, 0.45)
        if fightScore >= 0.62 then
            decision = "refuse"
        elseif canPay and (bravery >= 0.25 or odds >= 0.5) then
            decision = "pay"
        else
            decision = "flee"
        end
    end

    Tolls.EncounterCooldownByPair[cdKey] = now + ENCOUNTER_COOLDOWN_MS

    if decision == "pay" and canPay then
        deductNPCWealth(victimRecord, demandAmount)
        Tolls.PacifyTargetPair(lKey, vKey, at, PAID_PACIFICATION_HOURS)
        emitTollBeat(victimRecord, looterRecord, "looter_toll_paid", now)
        return true, "npc_toll_paid", {
            amount = demandAmount,
            looterKey = lKey,
            victimKey = vKey,
        }
    end

    if decision == "flee" or (decision == "pay" and not canPay) then
        emitTollBeat(victimRecord, looterRecord, "looter_toll_flee", now)
        if PNC.BehaviorFlee and type(PNC.BehaviorFlee.StartFlee) == "function" then
            for i = 1, #victimMembers do
                PNC.BehaviorFlee.StartFlee(victimMembers[i], {
                    threatX = looterRecord.x,
                    threatY = looterRecord.y,
                    reason = "looter_toll_intimidated",
                }, now)
            end
        end
        return true, "npc_toll_fled", {
            amount = demandAmount,
            looterKey = lKey,
            victimKey = vKey,
        }
    end

    -- Refusal -> escalate to live hostility/war between looter squad and victim team!
    emitTollBeat(victimRecord, looterRecord, "looter_toll_refused", now)
    if PNC.CeasefireService and type(PNC.CeasefireService.RevokeCeasefire) == "function" then
        PNC.CeasefireService.RevokeCeasefire(vKey, lKey, "toll_refused")
    end
    if looterFaction and victimFactionID and Factions
        and type(Factions.DeclareWar) == "function"
    then
        Factions.DeclareWar(looterFaction.id, victimFactionID, {
            worldAgeHours = at,
            reason = "scripted",
            instigatorFactionID = looterFaction.id,
        })
    end
    local hostileUntil = now + 60000
    for i = 1, #looterMembers do
        local m = looterMembers[i]
        m.runtime = m.runtime or {}
        m.runtime.factionSelfDefenseUntil = math.max(
            tonumber(m.runtime.factionSelfDefenseUntil) or 0,
            hostileUntil
        )
        m.isHostile = true
    end
    for i = 1, #victimMembers do
        local v = victimMembers[i]
        v.runtime = v.runtime or {}
        v.runtime.factionSelfDefenseUntil = math.max(
            tonumber(v.runtime.factionSelfDefenseUntil) or 0,
            hostileUntil
        )
    end
    return true, "npc_toll_refused_combat", {
        amount = demandAmount,
        looterKey = lKey,
        victimKey = vKey,
    }
end

local function isWithinMobileRange(a, b)
    local ax = a and (a.getX and tonumber(a:getX()) or tonumber(a.x)) or nil
    local ay = a and (a.getY and tonumber(a:getY()) or tonumber(a.y)) or nil
    local az = a and (a.getZ and tonumber(a:getZ()) or tonumber(a.z)) or 0
    local bx = b and (b.getX and tonumber(b:getX()) or tonumber(b.x)) or nil
    local by = b and (b.getY and tonumber(b:getY()) or tonumber(b.y)) or nil
    local bz = b and (b.getZ and tonumber(b:getZ()) or tonumber(b.z)) or 0
    if not ax or not ay or not bx or not by then return false end
    if math.abs(az - bz) >= 1 then return false end
    local dx = ax - bx
    local dy = ay - by
    return (dx * dx + dy * dy) <= MOBILE_TOLL_RANGE_SQ
end

---Bounded 1s encounter pump for mobile looter groups (players + neutral NPCs)
---and settled looters encountering neutral NPCs/teams.
function Tolls.PumpMobileAndNPCEncounters(now, at, insideByPlayer)
    now = nowMs(now)
    at = tonumber(at) or H.WorldAgeHours()
    local registry = PNC.Registry
    if not registry then return 0 end

    -- Collect one live representative per active looter group (bounded).
    local repsByGroup = {}
    local repList = {}
    local scanned = 0
    local function considerRecord(rec)
        if scanned >= MAX_LIVE_LOOTER_SCANS then return end
        if type(rec) ~= "table" or rec.alive == false then return end
        if rec.health and rec.health.state == "incapacitated" then return end
        if not Tolls.IsLooterRecord(rec) then return end
        local fac = factionOf(rec)
        local gKey = Tolls.LooterGroupKey(rec, fac)
        if not gKey or repsByGroup[gKey] then return end
        scanned = scanned + 1
        repsByGroup[gKey] = {
            record = rec,
            faction = fac,
            groupKey = gKey,
        }
        repList[#repList + 1] = repsByGroup[gKey]
    end

    if type(registry.ForEachLive) == "function" then
        registry.ForEachLive(function(rec) considerRecord(rec) end)
    elseif type(registry.Data) == "table" then
        for _, rec in pairs(registry.Data) do
            if rec.presenceState == (PNC.Const and PNC.Const.PRESENCE_LIVE or "live") then
                considerRecord(rec)
            end
        end
    end

    local triggered = 0
    for i = 1, #repList do
        local entry = repList[i]
        local looter = entry.record
        local fac = entry.faction
        local isMobileLooter = fac ~= nil
            and Factions and type(Factions.IsMobileTollFaction) == "function"
            and Factions.IsMobileTollFaction(fac) == true

        -- 1. Mobile looter group vs. Players (settled looters are already
        --    handled by static community territory in Tolls.Pump).
        if isMobileLooter and Core and type(Core.ForEachPlayer) == "function" then
            Core.ForEachPlayer(function(player)
                local key = H.PlayerKey(player, at)
                if not key then return end
                local playerFaction = Factions
                    and Factions.GetDiplomacyFactionForPlayerKey
                    and Factions.GetDiplomacyFactionForPlayerKey(key) or nil
                if H.Eligible(fac, playerFaction, key, at)
                    and isWithinMobileRange(looter, player)
                then
                    if type(insideByPlayer) == "table" then
                        insideByPlayer[key] = insideByPlayer[key] or {}
                        insideByPlayer[key][fac.id] = true
                    end
                    local previous = Tolls.InsideByPlayerKey[key] or {}
                    if not previous[fac.id] and not Tolls.PendingByPlayerKey[key] then
                        local squadCount = countNearbySquadMembers(
                            looter,
                            function(r) return Tolls.LooterGroupKey(r, factionOf(r)) end,
                            16
                        )
                        local mobileSite = {
                            id = "mobile:" .. tostring(fac.id),
                            name = tostring(fac.name or "Looters") .. " Patrol",
                            currentPopulation = squadCount,
                            mobile = true,
                        }
                        if H.CreateDemand(player, key, fac, mobileSite, at) then
                            emitTollBeat(looter, player, "looter_toll_demand", now)
                            triggered = triggered + 1
                        end
                    end
                end
            end)
        end

        -- 2. Any looter squad (mobile OR settled) vs. Neutral NPCs / Other Teams!
        local lx = tonumber(looter.x)
        local ly = tonumber(looter.y)
        if lx and ly then
            local nearby
            if PNC.SpatialIndex and type(PNC.SpatialIndex.QueryNPCs) == "function" then
                nearby = PNC.SpatialIndex.QueryNPCs(lx, ly, MOBILE_TOLL_RANGE) or {}
            else
                nearby = {}
                for _, rec in pairs(registry.Data or {}) do
                    if type(rec) == "table" and rec.alive ~= false then
                        nearby[#nearby + 1] = rec
                    end
                end
            end
            local handledVictims = {}
            local limit = math.min(#nearby, MAX_NEARBY_VICTIMS)
            for j = 1, limit do
                local victim = nearby[j]
                if victim and victim.id ~= looter.id
                    and victim.alive ~= false
                    and (not victim.health or victim.health.state ~= "incapacitated")
                    and not Tolls.IsLooterRecord(victim)
                    and isWithinMobileRange(looter, victim)
                then
                    local vKey = Tolls.VictimGroupKey(victim)
                    if vKey and not handledVictims[vKey] then
                        handledVictims[vKey] = true
                        local ok = Tolls.ResolveNPCTollEncounter(
                            looter,
                            fac,
                            victim,
                            { now = now, worldAgeHours = at }
                        )
                        if ok then
                            triggered = triggered + 1
                        end
                    end
                end
            end
        end
    end
    return triggered
end

function Tolls.ResetEncounters()
    Tolls.NPCPacifiedByPair = {}
    Tolls.EncounterCooldownByPair = {}
end

return Tolls
