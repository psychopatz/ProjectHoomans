-- Target-agnostic mobile & NPC-vs-NPC looter hold-up encounters.
--
-- Runs an O(active) staged conversation state machine driven directly by
-- `world_looter_tollDialogue` (`dialogue semantic.world.toll.demand`):
--   Stage 1 (DEMANDING):  Looter inspects target cash/items via MarketSense,
--                         faces target, holds fire, and speaks the demand beat.
--   Stage 2 (RESPONDING): ~2.8s later, neutral NPC/team evaluates traits +
--                         MarketSense value + combat odds and speaks reply
--                         (pay / refuse / flee).
--   Stage 3 (RESOLVING):  ~1.5s later, looter speaks final line and resolves:
--                         pay -> 24h truce; refuse -> firefight/war;
--                         flee -> looter barks chase line & turns aggro!
--
-- Strictly excludes player-owned companions (tolled once via their player) and
-- provoked-hostile neutral NPCs (extortion is exclusively a looter MO).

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
local PLAYER_MOBILE_TOLL_RANGE = 10
local PLAYER_MOBILE_TOLL_RANGE_SQ = PLAYER_MOBILE_TOLL_RANGE * PLAYER_MOBILE_TOLL_RANGE
local ENCOUNTER_COOLDOWN_MS = 15000
local PAID_PACIFICATION_HOURS = 24
local STANDOFF_REPLY_DELAY_MS = 2800
local STANDOFF_RESOLVE_DELAY_MS = 1500
local MAX_LIVE_LOOTER_SCANS = 16
local MAX_NEARBY_VICTIMS = 12

Tolls.NPCPacifiedByPair = Tolls.NPCPacifiedByPair or {}
Tolls.EncounterCooldownByPair = Tolls.EncounterCooldownByPair or {}
Tolls.ActiveStandoffs = Tolls.ActiveStandoffs or {}
Tolls.ActiveStandoffCount = tonumber(Tolls.ActiveStandoffCount) or 0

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

local function isPlayerOwnedCompanion(record)
    if type(record) ~= "table" then return false end
    return record.recruited == true
        or (record.ownerUsername ~= nil and tostring(record.ownerUsername) ~= "")
        or (record.ownerOnlineID ~= nil)
        or (record.ownerPlayerKey ~= nil and tostring(record.ownerPlayerKey) ~= "")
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

---O(1) hold-fire standoff check used by AreNPCsEnemies & FactionBehavior_Intent.
function Tolls.IsStandoffActive(actorA, actorB)
    if Tolls.ActiveStandoffCount > 0 and type(actorA) == "table" and type(actorB) == "table" then
        local lA = Tolls.LooterGroupKey(actorA, factionOf(actorA))
        local vB = Tolls.VictimGroupKey(actorB)
        if lA and vB and Tolls.ActiveStandoffs[pairKey(lA, vB)] then
            return true
        end
        local lB = Tolls.LooterGroupKey(actorB, factionOf(actorB))
        local vA = Tolls.VictimGroupKey(actorA)
        if lB and vA and Tolls.ActiveStandoffs[pairKey(lB, vA)] then
            return true
        end
    end
    -- Check active pending player demand so neither the looter nor the player's
    -- companions open fire while the player is reading/answering the toll.
    local _, fidA = factionOf(actorA)
    local _, fidB = factionOf(actorB)
    for _, demand in pairs(Tolls.PendingByPlayerKey or {}) do
        if type(demand) == "table" and demand.factionID then
            if (fidA and fidA == demand.factionID) or (fidB and fidB == demand.factionID) then
                return true
            end
        end
    end
    return false
end

local function demandRoleForTribute(tribute)
    local mode = type(tribute) == "table" and tostring(tribute.tributeMode or tribute.mode or "") or ""
    if mode == "item_and_cash" then return "toll_demand_item_cash_open" end
    if mode == "item_only" then return "toll_demand_item_open" end
    return "toll_demand_cash_open"
end

local tollBeatHookRegistered = false

local function ensureTollBeatHookRegistered(Beats)
    if tollBeatHookRegistered or type(Beats) ~= "table"
        or type(Beats.RegisterHook) ~= "function"
    then
        return
    end
    tollBeatHookRegistered = true
    Beats.RegisterHook("world.toll.demand", {
        eventTypes = { "world.toll.demand" },
        priority = 100,
        cooldownMs = 0,
        evaluate = function(_, payload)
            if type(Beats.BuildWorldThread) ~= "function" then return nil end
            local speaker = payload and (payload.speaker or payload.anchor)
            if type(speaker) ~= "table" then return nil end
            local partner = payload and payload.partner or nil
            return Beats.BuildWorldThread(speaker, partner, {
                refPrefix = "looter_toll:" .. tostring(speaker.id or "looter"),
                lane = "scene",
                sceneKey = payload and payload.sceneKey or nil,
                family = "world_looter_toll",
                poolID = "semantic.world.toll.demand",
                eventType = "world_looter_toll",
                domain = "combat",
                channel = "combat",
                topic = "looter_toll",
                openAct = "INFORM",
                openRole = tostring(payload.role or "toll_demand_cash_open"),
                priority = 100,
                pumpImmediately = true,
                interruptAmbient = true,
                cooldowns = { ambientMs = 0, familyMs = 0, speakerMs = 0 },
                tokens = payload.tokens,
                allowInCombat = true,
                context = { topic = "looter_toll" },
            })
        end,
    })
end

function Tolls.AcquireTollSceneLock(sceneKey, leaderRecord, squadMembers, ttlMs, now)
    local transport = PNC.ConvoEngine and PNC.ConvoEngine.SpeechTransport or nil
    if not transport or type(transport.AcquireSceneLock) ~= "function" then return false end
    local ids = {}
    local seen = {}
    local function push(rec)
        if type(rec) == "table" and rec.id ~= nil then
            local id = tostring(rec.id)
            if not seen[id] then
                seen[id] = true
                ids[#ids + 1] = id
            end
        end
    end
    push(leaderRecord)
    if type(squadMembers) == "table" then
        for i = 1, #squadMembers do push(squadMembers[i]) end
    elseif type(leaderRecord) == "table" then
        local _, members = countNearbySquadMembers(
            leaderRecord,
            function(r) return Tolls.LooterGroupKey(r, factionOf(r)) end,
            18
        )
        for i = 1, #(members or {}) do push(members[i]) end
    end
    if #ids == 0 then return false end
    return transport.AcquireSceneLock(sceneKey, ids, {
        ownerFamily = "world_looter_toll",
        ownerTopic = "looter_toll",
        minPriority = 95,
        ttlMs = tonumber(ttlMs) or 125000,
        now = now,
    })
end

function Tolls.ReleaseTollSceneLock(sceneKey)
    local transport = PNC.ConvoEngine and PNC.ConvoEngine.SpeechTransport or nil
    if not transport or type(transport.ReleaseSceneLock) ~= "function" then return false end
    return transport.ReleaseSceneLock(sceneKey)
end

---Emits an actor-agnostic overhead dialogue beat from `world_looter_tollDialogue`
---(`dialogue semantic.world.toll.demand`) with MarketSense slot tokens.
function Tolls.EmitTollConvoBeat(speaker, partner, role, tributeOrDemand, now)
    local Beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
    if not Beats or type(Beats.Emit) ~= "function" then return false end
    ensureTollBeatHookRegistered(Beats)
    local amount = tributeOrDemand and (tributeOrDemand.amount or tributeOrDemand.cashAmount) or 0
    local itemName = tributeOrDemand and tributeOrDemand.itemName or "gear"
    local partnerName = "stranger"
    local actorRef = PNC.ActorReference
    if type(actorRef) == "table" and type(actorRef.NameFor) == "function" and partner ~= nil then
        partnerName = actorRef.NameFor(speaker, partner, {
            role = "vocative",
            unknownAddress = "stranger",
        }) or "stranger"
    end
    local tokens = {
        ["slot.toll.amount"] = tostring(amount),
        ["slot.item"] = tostring(itemName),
        ["listener.name"] = partnerName,
    }
    -- Attach canonical addressee pronouns via TokenFormatter (single source of truth).
    local Formatter = PNC.ConvoEngine and PNC.ConvoEngine.TokenFormatter or nil
    if Formatter and type(Formatter.AttachPronouns) == "function" then
        local pronounTarget = partner
        if pronounTarget == nil and type(tributeOrDemand) == "table" and tributeOrDemand.victimFemale ~= nil then
            pronounTarget = { female = tributeOrDemand.victimFemale == true }
        end
        if pronounTarget ~= nil then
            Formatter.AttachPronouns(tokens, "listener", pronounTarget)
        end
    end
    -- Interrupt any lower-priority ambient/gossip speech on the speaker so toll demands win.
    local Perf = PNC.ConvoEngine and PNC.ConvoEngine.SpeechPerformance or nil
    if Perf and type(Perf.Interrupt) == "function" and type(speaker) == "table" then
        pcall(Perf.Interrupt, speaker, "looter_toll_override", now)
    end
    Beats.Emit("world.toll.demand", {
        anchor = speaker,
        speaker = speaker,
        partner = partner,
        lane = "scene",
        sceneKey = type(tributeOrDemand) == "table" and tributeOrDemand.sceneKey or nil,
        role = tostring(role or "toll_demand_cash_open"),
        poolID = "semantic.world.toll.demand",
        priority = 100,
        pumpImmediately = true,
        interruptAmbient = true,
        tokens = tokens,
        allowInCombat = true,
    }, now)
    return true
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

local SNEAK_TOLL_RANGE_SQ = 6 * 6
local BUDGETED_LOS_OPTS = { budgeted = true }

local function canLooterPerceiveTarget(looter, target, maxRangeSqOverride)
    local lx = looter and (looter.getX and tonumber(looter:getX()) or tonumber(looter.x)) or nil
    local ly = looter and (looter.getY and tonumber(looter:getY()) or tonumber(looter.y)) or nil
    local lz = looter and (looter.getZ and tonumber(looter:getZ()) or tonumber(looter.z)) or 0
    local tx = target and (target.getX and tonumber(target:getX()) or tonumber(target.x)) or nil
    local ty = target and (target.getY and tonumber(target:getY()) or tonumber(target.y)) or nil
    local tz = target and (target.getZ and tonumber(target:getZ()) or tonumber(target.z)) or 0
    if not lx or not ly or not tx or not ty then return false, math.huge end
    if math.abs(lz - tz) >= 1 then return false, math.huge end
    local dx = lx - tx
    local dy = ly - ty
    local dSq = dx * dx + dy * dy
    local isSneaking = target.isSneaking and target:isSneaking() == true
    local baseSq = tonumber(maxRangeSqOverride) or MOBILE_TOLL_RANGE_SQ
    local maxSq = isSneaking and math.min(SNEAK_TOLL_RANGE_SQ, baseSq) or baseSq
    if dSq > maxSq then return false, dSq end

    -- Respect PNC.Perception shared budgeted LOS cache so players hiding
    -- behind walls, fences, or inside houses are never spotted through walls.
    if PNC.Perception and type(PNC.Perception.CheckTileLOS) == "function" then
        local clear = PNC.Perception.CheckTileLOS(lx, ly, lz, tx, ty, tz, BUDGETED_LOS_OPTS)
        if clear ~= true then
            return false, dSq
        end
    end
    return true, dSq
end

Tolls.CanLooterPerceiveTarget = canLooterPerceiveTarget

---Bounded 1s encounter pump for mobile looter groups (players + neutral NPCs)
---and settled looters encountering neutral NPCs/teams.
---Uses perception/LOS and picks the NEAREST perceived target (player or neutral
---NPC) so looters never short-circuit to a hidden player over a visible neutral.
function Tolls.PumpMobileAndNPCEncounters(now, at, insideByPlayer)
    now = nowMs(now)
    at = tonumber(at) or H.WorldAgeHours()
    local registry = PNC.Registry
    if not registry then return 0 end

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
        repsByGroup[gKey] = { record = rec, faction = fac, groupKey = gKey }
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
        local zombieDanger = PNC.Perception
            and type(PNC.Perception.FindImmediateZombieThreat) == "function"
            and PNC.Perception.FindImmediateZombieThreat(looter, 5.0) ~= nil
        local isMobileLooter = (not zombieDanger) and fac ~= nil
            and Factions and type(Factions.IsMobileTollFaction) == "function"
            and Factions.IsMobileTollFaction(fac) == true

        -- Find the NEAREST perceived eligible target (player OR neutral NPC/team)
        -- so looters naturally confront whoever they actually see closest first.
        local bestTarget = nil
        local bestKind = nil
        local bestDistSq = math.huge
        local bestPlayerKey = nil

        if isMobileLooter and Core and type(Core.ForEachPlayer) == "function" then
            Core.ForEachPlayer(function(player)
                local key = H.PlayerKey(player, at)
                if not key then return end
                local playerFaction = Factions
                    and Factions.GetDiplomacyFactionForPlayerKey
                    and Factions.GetDiplomacyFactionForPlayerKey(key) or nil
                if H.Eligible(fac, playerFaction, key, at) then
                    local previous = Tolls.InsideByPlayerKey[key] or {}
                    local alreadyEngaged = previous[fac.id] == true or Tolls.PendingByPlayerKey[key] ~= nil
                    if alreadyEngaged then
                        -- Cheap distance check only when already inside/engaged (skip Java LOS raycast).
                        local lx = tonumber(looter.x)
                        local ly = tonumber(looter.y)
                        local px = player and player.getX and tonumber(player:getX()) or nil
                        local py = player and player.getY and tonumber(player:getY()) or nil
                        if lx and ly and px and py then
                            local dx, dy = lx - px, ly - py
                            if (dx * dx + dy * dy) <= MOBILE_TOLL_RANGE_SQ and type(insideByPlayer) == "table" then
                                insideByPlayer[key] = insideByPlayer[key] or {}
                                insideByPlayer[key][fac.id] = true
                            end
                        end
                    else
                        local perceived, dSq = canLooterPerceiveTarget(looter, player, PLAYER_MOBILE_TOLL_RANGE_SQ)
                        if perceived then
                            if type(insideByPlayer) == "table" then
                                insideByPlayer[key] = insideByPlayer[key] or {}
                                insideByPlayer[key][fac.id] = true
                            end
                            if dSq < bestDistSq then
                                bestDistSq = dSq
                                bestTarget = player
                                bestKind = "player"
                                bestPlayerKey = key
                            end
                        end
                    end
                end
            end)
        end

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
            local limit = math.min(#nearby, MAX_NEARBY_VICTIMS)
            for j = 1, limit do
                local victim = nearby[j]
                if victim and victim.id ~= looter.id
                    and victim.alive ~= false
                    and (not victim.health or victim.health.state ~= "incapacitated")
                    and not isPlayerOwnedCompanion(victim)
                    and not Tolls.IsLooterRecord(victim)
                then
                    -- Cheap O(1) eligibility & distance gates BEFORE Java LOS raycast!
                    local vx = tonumber(victim.x)
                    local vy = tonumber(victim.y)
                    local dSqPre = (vx and vy) and ((lx - vx) * (lx - vx) + (ly - vy) * (ly - vy)) or math.huge
                    if dSqPre < bestDistSq and dSqPre <= MOBILE_TOLL_RANGE_SQ then
                        local vKey = Tolls.VictimGroupKey(victim)
                        local key = vKey and pairKey(entry.groupKey, vKey) or nil
                        local _, vFid = factionOf(victim)
                        local alreadyAtWar = fac and vFid and Factions and Factions.AreAtWar
                            and Factions.AreAtWar(fac.id, vFid) == true
                        if key and not alreadyAtWar
                            and not Tolls.ActiveStandoffs[key]
                            and not Tolls.IsTargetPacified(entry.groupKey, vKey, at)
                            and (tonumber(Tolls.EncounterCooldownByPair[key]) or 0) <= now
                        then
                            local perceived, dSq = canLooterPerceiveTarget(looter, victim)
                            if perceived and dSq < bestDistSq then
                                bestDistSq = dSq
                                bestTarget = victim
                                bestKind = "npc"
                                bestPlayerKey = nil
                            end
                        end
                    end
                end
            end
        end

        if bestKind == "player" and bestTarget and bestPlayerKey then
            -- If the player previously spared this faction freely, recognize their mercy and waive the toll!
            if PNC.CeasefireService and type(PNC.CeasefireService.WasSparedFreely) == "function"
                and PNC.CeasefireService.WasSparedFreely(bestPlayerKey, fac.id) == true
            then
                Factions.PacifyForPlayer(fac.id, bestPlayerKey, {
                    worldAgeHours = at,
                    durationHours = PAID_PACIFICATION_HOURS,
                    reason = "mercy_recognized_free_pass",
                })
                Tolls.EmitTollConvoBeat(looter, bestTarget, "toll_recognized_mercy_open", {}, now)
            else
                local squadCount, squadMembers = countNearbySquadMembers(
                    looter,
                    function(r) return Tolls.LooterGroupKey(r, factionOf(r)) end,
                    16
                )
                local mobileSite = {
                    id = "mobile:" .. tostring(fac.id),
                    name = tostring(fac.name or "Looters") .. " Patrol",
                    currentPopulation = squadCount,
                    leaderId = looter.id,
                    mobile = true,
                }
                if H.CreateDemand(bestTarget, bestPlayerKey, fac, mobileSite, at) then
                    local demand = Tolls.PendingByPlayerKey[bestPlayerKey]
                    local sceneKey = "scene:looter_toll:" .. tostring(demand and demand.id or bestPlayerKey)
                    if type(demand) == "table" then demand.sceneKey = sceneKey end
                    Tolls.AcquireTollSceneLock(sceneKey, looter, squadMembers, 125000, now)
                    -- Raise weapons on leader + up to 2 squadmates for visible hold-up choreography.
                    if PNC.Equipment and type(PNC.Equipment.ApplyCombatState) == "function" then
                        local raised = 0
                        for m = 1, #(squadMembers or {}) do
                            local mem = squadMembers[m]
                            local zBody = mem and PNC.Registry and PNC.Registry.GetLiveZombie
                                and PNC.Registry.GetLiveZombie(mem.id) or nil
                            if zBody then
                                pcall(PNC.Equipment.ApplyCombatState, zBody, mem, true)
                                raised = raised + 1
                                if raised >= 3 then break end
                            end
                        end
                    end
                    Tolls.EmitTollConvoBeat(
                        looter,
                        bestTarget,
                        demandRoleForTribute(demand),
                        demand,
                        now
                    )
                    triggered = triggered + 1
                end
            end
        elseif not zombieDanger and bestKind == "npc" and bestTarget then
            local ok = Tolls.ResolveNPCTollEncounter(
                looter,
                fac,
                bestTarget,
                { now = now, worldAgeHours = at }
            )
            if ok then
                triggered = triggered + 1
            end
        end
    end
    return triggered
end

function Tolls.ResetEncounters()
    Tolls.NPCPacifiedByPair = {}
    Tolls.EncounterCooldownByPair = {}
    Tolls.ActiveStandoffs = {}
    Tolls.ActiveStandoffCount = 0
    Tolls.PostRobberyByPlayerKey = {}
end

return Tolls
