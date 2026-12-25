-- Extensible registry for world-object vicinity and OnDeviceText semantic beats.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Beats = PNC.ConvoEngine.DialogueBeats or {}
PNC.ConvoEngine.DialogueBeats = Beats

local OBJECT_SCAN_INTERVAL_MS = 15000
local GLOBAL_OBJECT_BEAT_COOLDOWN_MS = 45000
local OBJECT_SCAN_RADIUS = 3
local DEVICE_TEXT_RADIUS = 12
local _deviceText = nil

local objectHooksById = {}
local objectHookList = {}
local objectHookCooldowns = {}

local deviceHooksById = {}
local deviceHookList = {}
local deviceHookCooldowns = {}

local nextObjectScanAt = 0
local globalObjectBeatCooldownUntil = 0
local lastScanAnchorState = {}
local lastScanAnchorOrder = {}
local MAX_SCAN_ANCHORS = 32
local SCAN_MOVE_THRESHOLD_SQ = 4 * 4
Beats.WorldObjectGridScans = tonumber(Beats.WorldObjectGridScans) or 0

local _sortDir, _sortNow = nil, 0

local function compareMemberChat(m1, m2)
    local c1 = _sortDir.ResolveVoiceProfile(m1, _sortNow).chattiness or 1.0
    local c2 = _sortDir.ResolveVoiceProfile(m2, _sortNow).chattiness or 1.0
    if c1 ~= c2 then return c1 > c2 end
    return tostring(m1.id or "") < tostring(m2.id or "")
end

local function compareHookPriority(a, b)
    if a.priority ~= b.priority then
        return a.priority > b.priority
    end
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
    for i = #list, 1, -1 do
        list[i] = nil
    end
    for _, hook in pairs(byId) do
        list[#list + 1] = hook
    end
    safeSort(list, compareHookPriority)
    return list
end

local function nowMs(at)
    if at ~= nil then return tonumber(at) or 0 end
    if PNC.Core and type(PNC.Core.Now) == "function" then
        return tonumber(PNC.Core.Now()) or 0
    end
    if type(getTimestampMs) == "function" then
        return tonumber(getTimestampMs()) or 0
    end
    return 0
end

local function safeCall(obj, method, ...)
    if not obj or type(obj[method]) ~= "function" then return nil end
    local ok, val = pcall(obj[method], obj, ...)
    if ok then return val end
    return nil
end

function Beats.RegisterObjectBeatHook(id, spec)
    id = tostring(id or "")
    if id == "" or type(spec) ~= "table"
        or type(spec.matches) ~= "function"
        or type(spec.evaluate) ~= "function"
    then
        return false
    end
    objectHooksById[id] = {
        id = id,
        priority = tonumber(spec.priority) or 25,
        cooldownMs = math.max(0, tonumber(spec.cooldownMs) or 60000),
        maxDistance = math.min(OBJECT_SCAN_RADIUS, math.max(1, tonumber(spec.maxDistance) or OBJECT_SCAN_RADIUS)),
        matches = spec.matches,
        evaluate = spec.evaluate,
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
    for i = 1, #objectHookList do
        out[i] = objectHookList[i].id
    end
    return out
end

function Beats.RegisterDeviceTextHook(id, spec)
    id = tostring(id or "")
    if id == "" or type(spec) ~= "table"
        or type(spec.matches) ~= "function"
        or type(spec.evaluate) ~= "function"
    then
        return false
    end
    deviceHooksById[id] = {
        id = id,
        priority = tonumber(spec.priority) or 35,
        cooldownMs = math.max(0, tonumber(spec.cooldownMs) or 35000),
        maxDistance = math.max(1, tonumber(spec.maxDistance) or DEVICE_TEXT_RADIUS),
        matches = spec.matches,
        evaluate = spec.evaluate,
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
    for i = 1, #deviceHookList do
        out[i] = deviceHookList[i].id
    end
    return out
end

function Beats.GetObjectHookAuditEntries(at)
    local now = nowMs(at)
    local out = {}
    for i = 1, #objectHookList do
        local h = objectHookList[i]
        local untilAt = tonumber(objectHookCooldowns[h.id]) or 0
        out[i] = {
            id = h.id,
            priority = h.priority,
            cooldownMs = h.cooldownMs,
            cooldownRemainingMs = math.max(0, untilAt - now),
        }
    end
    return out
end

function Beats.GetDeviceHookAuditEntries(at)
    local now = nowMs(at)
    local out = {}
    for i = 1, #deviceHookList do
        local h = deviceHookList[i]
        local untilAt = tonumber(deviceHookCooldowns[h.id]) or 0
        out[i] = {
            id = h.id,
            priority = h.priority,
            cooldownMs = h.cooldownMs,
            cooldownRemainingMs = math.max(0, untilAt - now),
        }
    end
    return out
end

function Beats.GetWorldObjectAuditState(at)
    local now = nowMs(at)
    return {
        nextObjectScanRemainingMs = math.max(0, nextObjectScanAt - now),
        globalCooldownRemainingMs = math.max(0, globalObjectBeatCooldownUntil - now),
        deviceTextBucketCount = _deviceText and _deviceText.getBucketCount() or 0,
    }
end

local function buildContext(anchor, partner, now)
    local BC = PNC.ConvoEngine and PNC.ConvoEngine.BeatContext or nil
    if BC and type(BC.Build) == "function" then
        return BC.Build(anchor, partner, { now = now, inCombat = false })
    end
    return { now = now, actor = {}, env = {}, tokens = {} }
end

local function getCellSafe()
    if type(getCell) == "function" then
        local c = getCell()
        if c then return c end
    end
    if type(getWorld) == "function" then
        local w = getWorld()
        if w and type(w.getCell) == "function" then
            return safeCall(w, "getCell")
        end
    end
    return nil
end

local function countAndGetObjects(sq)
    local objs = safeCall(sq, "getObjects")
    if not objs then return nil, 0 end
    if type(objs.size) == "function" and type(objs.get) == "function" then
        return objs, tonumber(safeCall(objs, "size")) or 0
    end
    if type(objs) == "table" then
        return objs, #objs
    end
    return nil, 0
end

local function objectAt(objs, idx)
    if type(objs.get) == "function" then
        return safeCall(objs, "get", idx - 1)
    end
    return objs[idx]
end

function Beats.CheckNearbyWorldObjects(now)
    now = nowMs(now)
    if now < nextObjectScanAt or now < globalObjectBeatCooldownUntil then
        return false
    end
    nextObjectScanAt = now + OBJECT_SCAN_INTERVAL_MS
    if #objectHookList == 0 then
        return false
    end
    local anchor, partner = nil, nil
    if type(Beats.FindCalmSpeakerNearPlayer) == "function" then
        anchor, partner = Beats.FindCalmSpeakerNearPlayer(now)
    end
    if not anchor then
        return false
    end
    local cell = getCellSafe()
    if not cell or type(cell.getGridSquare) ~= "function" then
        return false
    end

    local activeHooks = {}
    for i = 1, #objectHookList do
        local h = objectHookList[i]
        if now >= (tonumber(objectHookCooldowns[h.id]) or 0) then
            activeHooks[#activeHooks + 1] = h
        end
    end
    if #activeHooks == 0 then
        return false
    end

    local ax = math.floor(tonumber(anchor.x) or 0)
    local ay = math.floor(tonumber(anchor.y) or 0)
    local az = math.floor(tonumber(anchor.z) or 0)

    -- Gate IsoGridSquare scanning on room/building change or >= 4-tile movement so
    -- stationary NPCs execute 0 object scans across repeated ticks.
    local anchorKey = tostring(anchor.id or "anchor")
    local curSq = cell:getGridSquare(ax, ay, az)
    local curRoom = curSq and safeCall(curSq, "getRoom") or nil
    local curRoomName = curRoom and tostring(safeCall(curRoom, "getName") or curRoom) or ""
    local curBld = curSq and safeCall(curSq, "getBuilding") or nil
    local roomKey = curRoomName .. "|" .. tostring(curBld or "")
    local prevScan = lastScanAnchorState[anchorKey]
    if prevScan and prevScan.z == az and prevScan.roomKey == roomKey then
        local dx, dy = ax - prevScan.x, ay - prevScan.y
        if (dx * dx + dy * dy) < SCAN_MOVE_THRESHOLD_SQ then
            return false
        end
    end
    if not prevScan then
        while #lastScanAnchorOrder >= MAX_SCAN_ANCHORS do
            local oldest = table.remove(lastScanAnchorOrder, 1)
            lastScanAnchorState[oldest] = nil
        end
        lastScanAnchorOrder[#lastScanAnchorOrder + 1] = anchorKey
    end
    lastScanAnchorState[anchorKey] = { x = ax, y = ay, z = az, roomKey = roomKey }
    Beats.WorldObjectGridScans = (tonumber(Beats.WorldObjectGridScans) or 0) + 1
    -- Skip world-object banter scans for off-screen NPCs (> 16 tiles from players).
    local nearestDistSq = anchor.runtime and tonumber(anchor.runtime.nearestPlayerDistSq) or nil
    if nearestDistSq ~= nil and nearestDistSq > (16 * 16) then
        return false
    end
    local ctx = buildContext(anchor, partner, now)
    local worldCtx = PNC and PNC.WorldItemContext
    local inspectedObjects = 0
    local MAX_INSPECTED_OBJECTS = 128

    local function checkObject(obj, sq, distSq)
        if not obj or inspectedObjects >= MAX_INSPECTED_OBJECTS then return nil end
        inspectedObjects = inspectedObjects + 1
        for hi = 1, #activeHooks do
            local h = activeHooks[hi]
            if distSq <= (h.maxDistance * h.maxDistance) then
                local okM, matched = pcall(h.matches, obj, sq, anchor, ctx)
                if okM and matched == true then
                    local okE, plan = pcall(h.evaluate, obj, sq, anchor, partner, ctx)
                    if okE and type(plan) == "table" and (plan.opening or plan.replies) then
                        objectHookCooldowns[h.id] = now + h.cooldownMs
                        globalObjectBeatCooldownUntil = now + GLOBAL_OBJECT_BEAT_COOLDOWN_MS
                        Beats.StartThread(plan, now, ctx)
                        return h.id
                    end
                end
            end
        end
        return nil
    end

    local function inspectSquare(dx, dy)
        local distSq = dx * dx + dy * dy
        if worldCtx and worldCtx.GetSquareSnapshot then
            local snap = worldCtx.GetSquareSnapshot(cell, ax + dx, ay + dy, az, now)
            if snap and snap.square then
                local objs = snap.objects or {}
                for oi = 1, #objs do
                    local hitId = checkObject(objs[oi], snap.square, distSq)
                    if hitId then return hitId end
                    if inspectedObjects >= MAX_INSPECTED_OBJECTS then return nil end
                end
            end
        else
            local sq = safeCall(cell, "getGridSquare", ax + dx, ay + dy, az)
            if sq then
                local objs, n = countAndGetObjects(sq)
                for oi = 1, n do
                    local hitId = checkObject(objectAt(objs, oi), sq, distSq)
                    if hitId then return hitId end
                    if inspectedObjects >= MAX_INSPECTED_OBJECTS then return nil end
                end
            end
        end
        return nil
    end

    local hit0 = inspectSquare(0, 0)
    if hit0 then return true, hit0 end
    for ring = 1, OBJECT_SCAN_RADIUS do
        if inspectedObjects >= MAX_INSPECTED_OBJECTS then break end
        for d = -ring, ring do
            local h1 = inspectSquare(d, -ring)
            if h1 then return true, h1 end
            local h2 = inspectSquare(d, ring)
            if h2 then return true, h2 end
            if d > -ring and d < ring then
                local h3 = inspectSquare(-ring, d)
                if h3 then return true, h3 end
                local h4 = inspectSquare(ring, d)
                if h4 then return true, h4 end
            end
            if inspectedObjects >= MAX_INSPECTED_OBJECTS then break end
        end
    end
    return false
end

local DeviceText = require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_WorldObjects_DeviceText"
_deviceText = DeviceText.attach(Beats, {
    deviceHookList = deviceHookList,
    deviceHookCooldowns = deviceHookCooldowns,
    safeCall = safeCall,
    safeSort = safeSort,
    nowMs = nowMs,
    buildContext = buildContext,
    compareMemberChat = compareMemberChat,
    setSortContext = function(dir, now)
        _sortDir, _sortNow = dir, now
    end,
})

function Beats.ResetWorldObjectRuntime()
    nextObjectScanAt = 0
    globalObjectBeatCooldownUntil = 0
    lastScanAnchorState = {}
    lastScanAnchorOrder = {}
    Beats.WorldObjectGridScans = 0
    objectHookCooldowns = {}
    for k in pairs(deviceHookCooldowns) do deviceHookCooldowns[k] = nil end
    _deviceText.reset()
end

local function onDeviceText(guid, codes, x, y, z, line, device)
    Beats.OnDeviceTextEvent(guid, codes, x, y, z, line, device, nil)
end

if Events and Events.OnDeviceText and not Beats._WorldObjectDeviceTextHooked then
    Events.OnDeviceText.Add(onDeviceText)
    Beats._WorldObjectDeviceTextHooked = true
end

return Beats
