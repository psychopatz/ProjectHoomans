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


local E = H.Encounters or {}
H.Encounters = E
E.nowMs = nowMs
E.clamp = clamp
E.pairKey = pairKey
E.factionOf = factionOf
E.isPlayerOwnedCompanion = isPlayerOwnedCompanion
E.demandRoleForTribute = demandRoleForTribute
E.countNearbySquadMembers = countNearbySquadMembers

require "PNC/Factions/FactionTollService/PNC_FactionTollService_Encounters_Standoffs"
require "PNC/Factions/FactionTollService/PNC_FactionTollService_Encounters_Pump"

function Tolls.ResetEncounters()
    Tolls.NPCPacifiedByPair = {}
    Tolls.EncounterCooldownByPair = {}
    Tolls.ActiveStandoffs = {}
    Tolls.ActiveStandoffCount = 0
    Tolls.PostRobberyByPlayerKey = {}
end

return Tolls
