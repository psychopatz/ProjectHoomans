-- World-object vicinity grid scan slice for PNC_SemanticBeats_WorldObjects (E7A).
-- Cohesive <= 160 LOC Boy-Scout slice; uses PC_RingCache for anchor dedup.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local RingCache = require "PsychopatzCore/Collections/PC_RingCache"

local Scan = {}

local OBJECT_SCAN_INTERVAL_MS = 15000
local GLOBAL_OBJECT_BEAT_COOLDOWN_MS = 45000
local OBJECT_SCAN_RADIUS = 3
local MAX_SCAN_ANCHORS = 32
local SCAN_MOVE_THRESHOLD_SQ = 4 * 4
local MAX_INSPECTED_OBJECTS = 128

function Scan.attach(Beats, deps)
    local objectHookList = deps.objectHookList
    local objectHookCooldowns = deps.objectHookCooldowns
    local safeCall = deps.safeCall
    local nowMs = deps.nowMs
    local buildContext = deps.buildContext

    local nextObjectScanAt = 0
    local globalObjectBeatCooldownUntil = 0
    local scanAnchorCache = RingCache.NewMap(MAX_SCAN_ANCHORS)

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
        if type(objs) == "table" then return objs, #objs end
        return nil, 0
    end

    local function objectAt(objs, idx)
        if type(objs.get) == "function" then return safeCall(objs, "get", idx - 1) end
        return objs[idx]
    end

    function Beats.CheckNearbyWorldObjects(now)
        now = nowMs(now)
        if now < nextObjectScanAt or now < globalObjectBeatCooldownUntil then return false end
        nextObjectScanAt = now + OBJECT_SCAN_INTERVAL_MS
        if #objectHookList == 0 then return false end

        local anchor, partner = nil, nil
        if type(Beats.FindCalmSpeakerNearPlayer) == "function" then
            anchor, partner = Beats.FindCalmSpeakerNearPlayer(now)
        end
        if not anchor then return false end
        local cell = getCellSafe()
        if not cell or type(cell.getGridSquare) ~= "function" then return false end

        local activeHooks = {}
        for i = 1, #objectHookList do
            local h = objectHookList[i]
            if now >= (tonumber(objectHookCooldowns[h.id]) or 0) then
                activeHooks[#activeHooks + 1] = h
            end
        end
        if #activeHooks == 0 then return false end

        local ax = math.floor(tonumber(anchor.x) or 0)
        local ay = math.floor(tonumber(anchor.y) or 0)
        local az = math.floor(tonumber(anchor.z) or 0)
        local anchorKey = tostring(anchor.id or "anchor")
        local curSq = cell:getGridSquare(ax, ay, az)
        local curRoom = curSq and safeCall(curSq, "getRoom") or nil
        local curRoomName = curRoom and tostring(safeCall(curRoom, "getName") or curRoom) or ""
        local curBld = curSq and safeCall(curSq, "getBuilding") or nil
        local roomKey = curRoomName .. "|" .. tostring(curBld or "")

        local prevScan = scanAnchorCache:Get(anchorKey)
        if prevScan and prevScan.z == az and prevScan.roomKey == roomKey then
            local dx, dy = ax - prevScan.x, ay - prevScan.y
            if (dx * dx + dy * dy) < SCAN_MOVE_THRESHOLD_SQ then return false end
        end
        scanAnchorCache:Put(anchorKey, { x = ax, y = ay, z = az, roomKey = roomKey })
        Beats.WorldObjectGridScans = (tonumber(Beats.WorldObjectGridScans) or 0) + 1

        local nearestDistSq = anchor.runtime and tonumber(anchor.runtime.nearestPlayerDistSq) or nil
        if nearestDistSq ~= nil and nearestDistSq > (16 * 16) then return false end

        local ctx = buildContext(anchor, partner, now)
        local worldCtx = PNC and PNC.WorldItemContext
        local inspectedObjects = 0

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
                local h1 = inspectSquare(d, -ring); if h1 then return true, h1 end
                local h2 = inspectSquare(d, ring); if h2 then return true, h2 end
                if d > -ring and d < ring then
                    local h3 = inspectSquare(-ring, d); if h3 then return true, h3 end
                    local h4 = inspectSquare(ring, d); if h4 then return true, h4 end
                end
                if inspectedObjects >= MAX_INSPECTED_OBJECTS then break end
            end
        end
        return false
    end

    return {
        reset = function()
            nextObjectScanAt = 0
            globalObjectBeatCooldownUntil = 0
            scanAnchorCache:Clear()
        end,
        getNextScanAt = function() return nextObjectScanAt end,
        getGlobalCooldownUntil = function() return globalObjectBeatCooldownUntil end,
    }
end

return Scan
