-- Extensible registry for world-object vicinity and Core-delegated OnDeviceText
-- semantic beats (E7A: ZERO duplicate Events.OnDeviceText.Add; subscribes to Core
-- PsychopatzCore.BroadcastDigest via PC_EngineSignals -> WorldEventAdapter).
-- Kahlua2-safe Lua 5.1; <= 250 LOC.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local CoreWorldAdapter = require "PsychopatzCore/WorldEvents/PsychopatzPZWorldEventAdapter"
local CoreDigest = require "PsychopatzCore/WorldKnowledge/PsychopatzBroadcastDigest"
local Scan = require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_WorldObjects_Scan"
local DeviceText = require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_WorldObjects_DeviceText"

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Beats = PNC.ConvoEngine.DialogueBeats or {}
PNC.ConvoEngine.DialogueBeats = Beats

local OBJECT_SCAN_RADIUS = 3
local DEVICE_TEXT_RADIUS = 12
local objectHooksById, objectHookList, objectHookCooldowns = {}, {}, {}
local deviceHooksById, deviceHookList, deviceHookCooldowns = {}, {}, {}
local _scan, _deviceText = nil, nil
Beats.WorldObjectGridScans = tonumber(Beats.WorldObjectGridScans) or 0

local _sortDir, _sortNow = nil, 0

local function compareMemberChat(m1, m2)
    local c1 = _sortDir.ResolveVoiceProfile(m1, _sortNow).chattiness or 1.0
    local c2 = _sortDir.ResolveVoiceProfile(m2, _sortNow).chattiness or 1.0
    if c1 ~= c2 then return c1 > c2 end
    return tostring(m1.id or "") < tostring(m2.id or "")
end

local function compareHookPriority(a, b)
    if a.priority ~= b.priority then return a.priority > b.priority end
    return a.id < b.id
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

local function rebuildSorted(byId, target)
    local list = target or {}
    for i = #list, 1, -1 do list[i] = nil end
    for _, hook in pairs(byId) do list[#list + 1] = hook end
    safeSort(list, compareHookPriority)
    return list
end

local function nowMs(at)
    if at ~= nil then return tonumber(at) or 0 end
    if PNC.Core and type(PNC.Core.Now) == "function" then return tonumber(PNC.Core.Now()) or 0 end
    if type(getTimestampMs) == "function" then return tonumber(getTimestampMs()) or 0 end
    return 0
end

local function safeCall(obj, method, ...)
    if not obj or type(obj[method]) ~= "function" then return nil end
    local ok, val = pcall(obj[method], obj, ...)
    return ok and val or nil
end

local function buildContext(anchor, partner, now)
    local BC = PNC.ConvoEngine and PNC.ConvoEngine.BeatContext or nil
    if BC and type(BC.Build) == "function" then
        return BC.Build(anchor, partner, { now = now, inCombat = false })
    end
    return { now = now, actor = {}, env = {}, tokens = {} }
end

function Beats.RegisterObjectBeatHook(id, spec)
    id = tostring(id or "")
    if id == "" or type(spec) ~= "table" or type(spec.matches) ~= "function" or type(spec.evaluate) ~= "function" then
        return false
    end
    objectHooksById[id] = {
        id = id, priority = tonumber(spec.priority) or 25,
        cooldownMs = math.max(0, tonumber(spec.cooldownMs) or 60000),
        maxDistance = math.min(OBJECT_SCAN_RADIUS, math.max(1, tonumber(spec.maxDistance) or OBJECT_SCAN_RADIUS)),
        matches = spec.matches, evaluate = spec.evaluate,
    }
    objectHookList = rebuildSorted(objectHooksById, objectHookList)
    return true
end

function Beats.UnregisterObjectBeatHook(id)
    id = tostring(id or "")
    if not objectHooksById[id] then return false end
    objectHooksById[id] = nil
    objectHookCooldowns[id] = nil
    objectHookList = rebuildSorted(objectHooksById, objectHookList)
    return true
end

function Beats.ListObjectBeatHooks()
    local out = {}
    for i = 1, #objectHookList do out[i] = objectHookList[i].id end
    return out
end

function Beats.RegisterDeviceTextHook(id, spec)
    id = tostring(id or "")
    if id == "" or type(spec) ~= "table" or type(spec.matches) ~= "function" or type(spec.evaluate) ~= "function" then
        return false
    end
    deviceHooksById[id] = {
        id = id, priority = tonumber(spec.priority) or 35,
        cooldownMs = math.max(0, tonumber(spec.cooldownMs) or 35000),
        maxDistance = math.max(1, tonumber(spec.maxDistance) or DEVICE_TEXT_RADIUS),
        matches = spec.matches, evaluate = spec.evaluate,
    }
    deviceHookList = rebuildSorted(deviceHooksById, deviceHookList)
    return true
end

function Beats.UnregisterDeviceTextHook(id)
    id = tostring(id or "")
    if not deviceHooksById[id] then return false end
    deviceHooksById[id] = nil
    deviceHookCooldowns[id] = nil
    deviceHookList = rebuildSorted(deviceHooksById, deviceHookList)
    return true
end

function Beats.ListDeviceTextHooks()
    local out = {}
    for i = 1, #deviceHookList do out[i] = deviceHookList[i].id end
    return out
end

function Beats.GetObjectHookAuditEntries(at)
    local now, out = nowMs(at), {}
    for i = 1, #objectHookList do
        local h = objectHookList[i]
        out[i] = {
            id = h.id, priority = h.priority, cooldownMs = h.cooldownMs,
            cooldownRemainingMs = math.max(0, (tonumber(objectHookCooldowns[h.id]) or 0) - now),
        }
    end
    return out
end

function Beats.GetDeviceHookAuditEntries(at)
    local now, out = nowMs(at), {}
    for i = 1, #deviceHookList do
        local h = deviceHookList[i]
        out[i] = {
            id = h.id, priority = h.priority, cooldownMs = h.cooldownMs,
            cooldownRemainingMs = math.max(0, (tonumber(deviceHookCooldowns[h.id]) or 0) - now),
        }
    end
    return out
end

function Beats.GetWorldObjectAuditState(at)
    local now = nowMs(at)
    return {
        nextObjectScanRemainingMs = math.max(0, (_scan and _scan.getNextScanAt() or 0) - now),
        globalCooldownRemainingMs = math.max(0, (_scan and _scan.getGlobalCooldownUntil() or 0) - now),
        deviceTextBucketCount = _deviceText and _deviceText.getBucketCount() or 0,
    }
end

_scan = Scan.attach(Beats, {
    objectHookList = objectHookList,
    objectHookCooldowns = objectHookCooldowns,
    safeCall = safeCall,
    nowMs = nowMs,
    buildContext = buildContext,
})

_deviceText = DeviceText.attach(Beats, {
    deviceHookList = deviceHookList,
    deviceHookCooldowns = deviceHookCooldowns,
    safeCall = safeCall,
    safeSort = safeSort,
    nowMs = nowMs,
    buildContext = buildContext,
    compareMemberChat = compareMemberChat,
    setSortContext = function(dir, now) _sortDir, _sortNow = dir, now end,
})

function Beats.ResetWorldObjectRuntime()
    if _scan then _scan.reset() end
    Beats.WorldObjectGridScans = 0
    for k in pairs(objectHookCooldowns) do objectHookCooldowns[k] = nil end
    for k in pairs(deviceHookCooldowns) do deviceHookCooldowns[k] = nil end
    if _deviceText then _deviceText.reset() end
end

local function onCoreBroadcastRaw(guid, codes, x, y, z, cleanLine, device)
    Beats.OnDeviceTextEvent(guid, codes, x, y, z, cleanLine, device, nil)
end

-- Subscribe to Core's sole OnDeviceText pipeline (zero duplicate Events.OnDeviceText.Add).
if CoreWorldAdapter and type(CoreWorldAdapter.InstallHooks) == "function" then
    CoreWorldAdapter.InstallHooks()
end
if CoreDigest and type(CoreDigest.RegisterRawListener) == "function" then
    CoreDigest.RegisterRawListener("pnc.world_objects.device_text", onCoreBroadcastRaw, 40)
    Beats._WorldObjectDeviceTextHooked = true
end

return Beats
