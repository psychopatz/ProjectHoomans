-- Event-driven immersion beats for Base Zone creation, shelter expansion
-- (open-air -> indoor), and modular room-zone designation.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Beats = PNC.ConvoEngine.DialogueBeats or {}
PNC.ConvoEngine.DialogueBeats = Beats

local okUtil, _pcUtil = pcall(require, "PsychopatzCore/Collections/PC_Util")
local PC_Util = (okUtil and type(_pcUtil) == "table") and _pcUtil or nil
local EventsBus = PsychopatzCore and PsychopatzCore.Events or nil

local BASE_BEAT_COOLDOWN_MS = 45000
local ROOM_BEAT_COOLDOWN_MS = 35000
local lastBeatAtByBase = {}
local lastRoomBeatAtByBase = {}

local function nowMs(at)
    if at ~= nil then return tonumber(at) or 0 end
    if PNC.Core and type(PNC.Core.Now) == "function" then
        return tonumber(PNC.Core.Now()) or 0
    end
    return 0
end

local function isAvailableColonist(record, colonyId, factionId)
    if type(record) ~= "table" or record.alive == false then return false end
    local rt = record.runtime
    if rt and (rt.target ~= nil or rt.attackAction ~= nil or rt.combatTarget ~= nil) then
        return false
    end
    if record.health and tostring(record.health.state or "normal") ~= "normal" then
        return false
    end
    local aff = record.affiliation or {}
    local recColony = tostring(aff.communityID or "")
    local recFaction = tostring(aff.factionID or record.factionId or record.factionID or "")
    if colonyId ~= "" and recColony == colonyId then return true end
    if factionId ~= "" and recFaction == factionId then return true end
    return false
end

local function safeSort(list, cmp)
    if PNC.Core and type(PNC.Core.Sort) == "function" then return PNC.Core.Sort(list, cmp) end
    local pcUtil = PsychopatzCore and PsychopatzCore.Util or nil
    if pcUtil and type(pcUtil.sort) == "function" then return pcUtil.sort(list, cmp) end
    for i = 2, #list do
        local key = list[i]
        local j = i - 1
        while j >= 1 and cmp(key, list[j]) do
            list[j + 1] = list[j]
            j = j - 1
        end
        list[j + 1] = key
    end
    return list
end

local function fallbackCompareId(a, b)
    return tostring(a.id or "") < tostring(b.id or "")
end

local function collectSpeakers(colonyId, factionId)
    local out = {}
    local records = PNC.Registry and PNC.Registry.Records or nil
    if type(records) ~= "table" then return out end
    for _, rec in pairs(records) do
        if isAvailableColonist(rec, colonyId, factionId) then
            local live = PNC.Registry.GetLiveZombie and PNC.Registry.GetLiveZombie(rec.id) or nil
            if live or rec.presenceState == (PNC.Const and PNC.Const.PRESENCE_LIVE or "live") then
                out[#out + 1] = rec
            end
        end
    end
    local cmp = (PC_Util and PC_Util.compareIdSafeAsc)
        or (PNC.Core and PNC.Core.CompareIdSafeAsc)
        or fallbackCompareId
    if PC_Util and type(PC_Util.sort) == "function" then
        PC_Util.sort(out, cmp)
    else
        safeSort(out, cmp)
    end
    return out
end

local function dispatchBaseBeat(baseId, rolePrefix, speakers, now, extraCooldownMap, cooldownMs)
    if not speakers or #speakers == 0 then return false, "no_speakers" end
    if type(Beats.BuildWorldThread) ~= "function" or type(Beats.StartThread) ~= "function" then
        return false, "beats_unavailable"
    end
    local cdMap = extraCooldownMap or lastBeatAtByBase
    local last = tonumber(cdMap[baseId]) or 0
    if last > 0 and (now - last) < (cooldownMs or BASE_BEAT_COOLDOWN_MS) then
        return false, "cooldown"
    end
    local anchor = speakers[1]
    local partner = speakers[2]
    local third = speakers[3]
    local plan = Beats.BuildWorldThread(anchor, partner, {
        refPrefix = "base_setup:" .. tostring(rolePrefix),
        family = "base_setup_" .. tostring(rolePrefix),
        poolID = "semantic.world.base.setup",
        eventType = "world_base_setup_beat",
        domain = "settlement",
        channel = "world",
        topic = "road_morale",
        openAct = rolePrefix == "open_air" and "WARN" or "REACT",
        replyAct = "AGREE",
        openRole = rolePrefix .. "_open",
        replyRole = rolePrefix .. "_reply",
        chimeRole = rolePrefix .. "_chime",
        third = third,
        priority = 36,
        delayMs = 1100,
        chimeDelayMs = 2300,
    })
    if not plan then return false, "no_plan" end
    cdMap[baseId] = now
    local tid, ok = Beats.StartThread(plan, now, { source = "base_setup", rolePrefix = rolePrefix })
    return ok == true, tid
end

function Beats.OnBaseCreated(payload, at)
    if type(payload) ~= "table" then return false, "invalid_payload" end
    local shelter = tostring(payload.shelterState or "")
    if shelter ~= "open_air" and shelter ~= "partial_shelter" and shelter ~= "enclosed_indoor" then
        return false, "shelter_unknown"
    end
    local baseId = tostring(payload.baseId or "base")
    local speakers = collectSpeakers(
        tostring(payload.colonyId or ""),
        tostring(payload.factionId or "")
    )
    return dispatchBaseBeat(baseId, shelter, speakers, nowMs(at), lastBeatAtByBase, BASE_BEAT_COOLDOWN_MS)
end

function Beats.OnBaseZoneChanged(payload, at)
    if type(payload) ~= "table" then return false, "invalid_payload" end
    local baseId = tostring(payload.baseId or "base")
    local now = nowMs(at)
    local base = PNC.BaseService and PNC.BaseService.Get and PNC.BaseService.Get(baseId) or nil
    local colonyId = tostring(payload.colonyId or (base and base.colonyId) or "")
    local factionId = tostring(payload.factionId or (base and base.factionId) or "")

    if payload.roomType and tostring(payload.roomType) ~= "" then
        local speakers = collectSpeakers(colonyId, factionId)
        return dispatchBaseBeat(baseId, "room_designated", speakers, now,
            lastRoomBeatAtByBase, ROOM_BEAT_COOLDOWN_MS)
    end

    local prev = tostring(payload.previousShelterState or "")
    local curr = tostring(payload.shelterState or "")
    if prev == "open_air" and (curr == "partial_shelter" or curr == "enclosed_indoor") then
        local speakers = collectSpeakers(colonyId, factionId)
        return dispatchBaseBeat(baseId, "walls_added", speakers, now,
            lastBeatAtByBase, BASE_BEAT_COOLDOWN_MS)
    end
    return false, "no_transition"
end

function Beats.ResetBaseSetupRuntime()
    lastBeatAtByBase = {}
    lastRoomBeatAtByBase = {}
end

if EventsBus and type(EventsBus.on) == "function" and not Beats._BaseSetupHooked then
    local Types = PNC.EventTypes or {}
    EventsBus.on(Types.BASE_CREATED or "projecthoomans.base.created", function(payload)
        Beats.OnBaseCreated(payload)
    end)
    EventsBus.on(Types.BASE_ZONE_CHANGED or "projecthoomans.base.zoneChanged", function(payload)
        Beats.OnBaseZoneChanged(payload)
    end)
    Beats._BaseSetupHooked = true
end

return Beats
