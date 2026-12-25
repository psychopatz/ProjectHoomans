local PC_RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
PNC = PNC or {}
PNC.Core = PNC.Core or {}
PNC.Runtime = PNC.Runtime or {}

local Core = PNC.Core
local RuntimeRole = PsychopatzCore and PsychopatzCore.RuntimeRole or nil
if not RuntimeRole then
    local loaded, value = pcall(
        require,
        "PsychopatzCore/Runtime/PC_RuntimeRole"
    )
    if loaded and type(value) == "table" then RuntimeRole = value end
end

local CoreDistance = PsychopatzCore and PsychopatzCore.Distance or nil
if not CoreDistance then
    local loadedDist, distValue = pcall(require, "PsychopatzCore/Spatial/PC_Distance")
    if loadedDist and type(distValue) == "table" then CoreDistance = distValue end
end

local function nowMillis()
    if getTimeInMillis then
        return getTimeInMillis()
    end
    if getTimestampMs then
        return getTimestampMs()
    end
    if getGameTime and getGameTime() and getGameTime().getWorldAgeHours then
        return math.floor((tonumber(getGameTime():getWorldAgeHours()) or 0) * 3600000)
    end
    return 0
end

function Core.IsClientOnly()
    if RuntimeRole and RuntimeRole.IsPureClient then
        return RuntimeRole.IsPureClient()
    end
    return PC_RuntimeRole.IsPureClient()
end

function Core.IsAuthority()
    if RuntimeRole and RuntimeRole.AllowsServerCode then
        return RuntimeRole.AllowsServerCode()
    end
    return not Core.IsClientOnly()
end

function Core.IsManagedNPCBody(zombie)
    local modData
    if not zombie or not zombie.getModData then
        return false
    end
    if Core.IsClientOnly() then
        local binding = PNC.MultiplayerBodyBinding
        return binding and binding.IsClientBody
            and binding.IsClientBody(zombie) == true or false
    end
    modData = zombie:getModData()
    if modData and (modData.PNC_Owner == "ProjectHoomans"
        or modData.PNC_NPC == true
        or modData.PNC_PersistedShell == true
        or (modData.PNC_UUID ~= nil and modData.PNC_BodyKind == "live"))
    then
        return true
    end
    -- PNCLive is persisted by some older body versions even when their Lua
    -- modData tag was only partially written. Reanimation explicitly clears
    -- this variable before releasing a corpse-created zombie to vanilla.
    if zombie.getVariableBoolean
        and (zombie:getVariableBoolean("PNCLive") == true
            or zombie:getVariableBoolean("PNCActor") == true)
    then
        return true
    end

    return false
end

-- Live IsoZombie instances use their ItemVisual script definitions when the
-- engine evaluates helmetFall().  The script Item is shared, so keep the
-- original ChanceToFall values and restore them at the end of the tick after
-- the managed NPC update has passed through the engine fall logic.
Core._VisualFallProtection = Core._VisualFallProtection or {}

function Core.ProtectClothingFromFall(item)
    if not item or not item.setChanceToFall then
        return false
    end
    item:setChanceToFall(0)
    return true
end

function Core.ProtectVisualClothingFromFall(zombie)
    local itemVisuals
    local visual
    local scriptItem
    local fullType
    local chanceToFall
    local state
    local i
    if not zombie or not zombie.getItemVisuals then
        return 0
    end
    itemVisuals = zombie:getItemVisuals()
    if not itemVisuals or not itemVisuals.size then
        return 0
    end
    for i = 0, itemVisuals:size() - 1 do
        visual = itemVisuals:get(i)
        scriptItem = visual and visual.getScriptItem
            and visual:getScriptItem() or nil
        fullType = visual and visual.getItemType
            and tostring(visual:getItemType() or "") or ""
        chanceToFall = scriptItem and scriptItem.getChanceToFall
            and tonumber(scriptItem:getChanceToFall()) or 0
        if scriptItem and fullType ~= "" and chanceToFall > 0
            and scriptItem.DoParam
        then
            state = Core._VisualFallProtection[fullType]
            if not state then
                state = { item = scriptItem, chanceToFall = chanceToFall }
                Core._VisualFallProtection[fullType] = state
            end
            scriptItem:DoParam("ChanceToFall", "0")
        end
    end
    return Core.TableSize(Core._VisualFallProtection)
end

function Core.RestoreVisualClothingFallProtection()
    local fullType
    local state
    for fullType, state in pairs(Core._VisualFallProtection) do
        if state.item and state.item.DoParam then
            state.item:DoParam("ChanceToFall", tostring(state.chanceToFall))
        end
        Core._VisualFallProtection[fullType] = nil
    end
end

function Core.Now()
    return nowMillis()
end

function Core.NowMs(override)
    if override ~= nil then
        return tonumber(override) or 0
    end
    return nowMillis()
end

function Core.Clamp(value, minValue, maxValue)
    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if util and type(util.clamp) == "function" then
        return util.clamp(value, minValue, maxValue)
    end
    local n = tonumber(value)
    if n == nil or n ~= n or n < minValue then
        return minValue
    end
    if n > maxValue then
        return maxValue
    end
    return n
end

function Core.Finite(value, fallback)
    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if util and type(util.finite) == "function" then
        return util.finite(value, fallback)
    end
    local n = tonumber(value)
    if n == nil or n ~= n or n == math.huge or n == -math.huge then
        return fallback
    end
    return n
end

function Core.Trim(value)
    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if util and type(util.trim) == "function" then
        return util.trim(value)
    end
    return string.match(tostring(value or ""), "^%s*(.-)%s*$") or ""
end

function Core.CompareStringAsc(a, b)
    return tostring(a) < tostring(b)
end

function Core.CompareIdAsc(a, b)
    return tostring(a.id) < tostring(b.id)
end

function Core.CompareIdSafeAsc(a, b)
    return tostring(a.id or "") < tostring(b.id or "")
end

function Core.Round(value)
    if value >= 0 then
        return math.floor(value + 0.5)
    end
    return math.ceil(value - 0.5)
end

function Core.DistanceSq(x1, y1, x2, y2)
    if CoreDistance and type(CoreDistance.DistanceSq) == "function" then
        return CoreDistance.DistanceSq(x1, y1, x2, y2)
    end
    local dx = x2 - x1
    local dy = y2 - y1
    return (dx * dx) + (dy * dy)
end

function Core.Distance(x1, y1, x2, y2)
    if CoreDistance and type(CoreDistance.Distance) == "function" then
        return CoreDistance.Distance(x1, y1, x2, y2)
    end
    return math.sqrt(Core.DistanceSq(x1, y1, x2, y2))
end

function Core.TableSize(tbl)
    local count = 0
    if type(tbl) ~= "table" then
        return 0
    end
    for _, _ in pairs(tbl) do
        count = count + 1
    end
    return count
end

function Core.ShallowCopy(tbl)
    local copy = {}
    if type(tbl) ~= "table" then
        return copy
    end
    for key, value in pairs(tbl) do
        copy[key] = value
    end
    return copy
end

function Core.DeepCopy(tbl)
    local copy = {}
    local key
    local value
    if type(tbl) ~= "table" then
        return tbl
    end
    for key, value in pairs(tbl) do
        if type(value) == "table" then
            copy[key] = Core.DeepCopy(value)
        else
            copy[key] = value
        end
    end
    return copy
end

local _idGenSeq = 0

function Core.GenerateID(prefix)
    local rand = tonumber(ZombRand and ZombRand(1000000)) or 0
    local suffix = (rand + _idGenSeq) % 1000000
    _idGenSeq = (_idGenSeq + 1) % 1000000
    local id = tostring(prefix or "pnc")
        .. "_"
        .. tostring(nowMillis())
        .. "_"
        .. tostring(suffix)
    return id
end

function Core.ResolvePlayerByOnlineID(onlineID)
    local players
    local i
    local player
    if onlineID == nil then
        return nil
    end
    if PNC.SpatialIndex and PNC.SpatialIndex.FindPlayerByOnlineID then
        player = PNC.SpatialIndex.FindPlayerByOnlineID(onlineID)
        if player then return player end
    end
    if PC_RuntimeRole.IsServer() and getOnlinePlayers then
        players = getOnlinePlayers()
        if players then
            for i = 0, players:size() - 1 do
                player = players:get(i)
                if player and player:getOnlineID() == onlineID then
                    return player
                end
            end
        end
    end
    if getNumActivePlayers and getSpecificPlayer then
        for i = 0, getNumActivePlayers() - 1 do
            player = getSpecificPlayer(i)
            if player and player:getOnlineID() == onlineID then
                return player
            end
        end
    end
    return nil
end

function Core.ResolvePlayerByUsername(username)
    local players
    local i
    local player
    if not username then
        return nil
    end
    if PNC.SpatialIndex and PNC.SpatialIndex.FindPlayerByUsername then
        player = PNC.SpatialIndex.FindPlayerByUsername(username)
        if player then return player end
    end
    if PC_RuntimeRole.IsServer() and getOnlinePlayers then
        players = getOnlinePlayers()
        if players then
            for i = 0, players:size() - 1 do
                player = players:get(i)
                if player and player.getUsername and player:getUsername() == username then
                    return player
                end
            end
        end
    end
    if getNumActivePlayers and getSpecificPlayer then
        for i = 0, getNumActivePlayers() - 1 do
            player = getSpecificPlayer(i)
            if player and player.getUsername and player:getUsername() == username then
                return player
            end
        end
    end
    return nil
end

local function defaultSortLess(a, b)
    if type(a) == "number" and type(b) == "number" then
        return a < b
    end
    return tostring(a) < tostring(b)
end

function Core.Sort(list, comp)
    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if util and type(util.sort) == "function" then
        return util.sort(list, comp or defaultSortLess)
    end
    if type(list) ~= "table" then return list end
    local n = #list
    if n <= 1 then return list end
    local lt = comp or defaultSortLess
    for startIdx = math.floor(n / 2), 1, -1 do
        local root = startIdx
        while root * 2 <= n do
            local child = root * 2
            local swap = root
            if lt(list[swap], list[child]) then swap = child end
            if child + 1 <= n and lt(list[swap], list[child + 1]) then swap = child + 1 end
            if swap == root then break end
            list[root], list[swap] = list[swap], list[root]
            root = swap
        end
    end
    for endIdx = n, 2, -1 do
        list[endIdx], list[1] = list[1], list[endIdx]
        local root = 1
        local limit = endIdx - 1
        while root * 2 <= limit do
            local child = root * 2
            local swap = root
            if lt(list[swap], list[child]) then swap = child end
            if child + 1 <= limit and lt(list[swap], list[child + 1]) then swap = child + 1 end
            if swap == root then break end
            list[root], list[swap] = list[swap], list[root]
            root = swap
        end
    end
    return list
end

function Core.ForEachPlayer(callback)
    if type(callback) ~= "function" then
        return
    end
    local corePlayers = PsychopatzCore and PsychopatzCore.Players or nil
    if corePlayers and type(corePlayers.ForEachAuthorityPlayer) == "function" then
        corePlayers.ForEachAuthorityPlayer(callback)
        return
    end
    local players
    local i
    local player
    local visited = false
    if PC_RuntimeRole.IsServer() and getOnlinePlayers then
        players = getOnlinePlayers()
        if players then
            for i = 0, players:size() - 1 do
                player = players:get(i)
                if player then
                    visited = true
                    callback(player)
                end
            end
            -- An empty hosted-server list is not authoritative evidence that
            -- no local player exists.  Fall through to getSpecificPlayer so
            -- presence, spatial indexing, and roster delivery all agree in
            -- single-player and listen-server sessions.
            if visited then return end
        end
    end
    if getNumActivePlayers and getSpecificPlayer then
        for i = 0, getNumActivePlayers() - 1 do
            player = getSpecificPlayer(i)
            if player then
                callback(player)
            end
        end
    end
end

function Core.GetNearestPlayerPosition(x, y)
    local bestDistSq = math.huge
    local best = nil
    Core.ForEachPlayer(function(player)
        local distSq = Core.DistanceSq(x, y, player:getX(), player:getY())
        if distSq < bestDistSq then
            bestDistSq = distSq
            best = {
                player = player,
                x = player:getX(),
                y = player:getY(),
                z = player:getZ(),
                distSq = distSq,
            }
        end
    end)
    return best
end

local LOG_THROTTLE_MAX_KEYS = 256
local logThrottleState = {}
local logThrottleKeyCount = 0

function Core.ResetLogThrottle()
    logThrottleState = {}
    logThrottleKeyCount = 0
end

function Core.Log(level, message)
    print("[PNC][" .. tostring(level or "INFO") .. "] " .. tostring(message or ""))
end

function Core.LogThrottled(level, key, intervalMs, messageOrFn)
    local now = Core.Now and Core.Now() or 0
    local windowMs = math.max(0, tonumber(intervalMs) or 2000)
    local k = tostring(key or "default")
    local entry = logThrottleState[k]
    if entry and windowMs > 0 and (now - entry.lastAt) < windowMs and now >= entry.lastAt then
        entry.suppressed = entry.suppressed + 1
        return false
    end
    local suppressed = entry and entry.suppressed or 0
    if not entry then
        if logThrottleKeyCount >= LOG_THROTTLE_MAX_KEYS then
            logThrottleState = {}
            logThrottleKeyCount = 0
        end
        entry = { lastAt = now, suppressed = 0 }
        logThrottleState[k] = entry
        logThrottleKeyCount = logThrottleKeyCount + 1
    else
        entry.lastAt = now
        entry.suppressed = 0
    end
    local msg
    if type(messageOrFn) == "function" then
        msg = tostring(messageOrFn() or "")
    else
        msg = tostring(messageOrFn or "")
    end
    if suppressed > 0 then
        msg = "[suppressed=" .. tostring(suppressed) .. "] " .. msg
    end
    Core.Log(level, msg)
    return true
end

function Core.LogInfo(message)
    Core.Log("INFO", message)
end

function Core.LogInfoThrottled(key, intervalMs, messageOrFn)
    return Core.LogThrottled("INFO", key, intervalMs, messageOrFn)
end

function Core.LogWarn(message)
    Core.Log("WARN", message)
end

function Core.LogWarnThrottled(key, intervalMs, messageOrFn)
    return Core.LogThrottled("WARN", key, intervalMs, messageOrFn)
end

function Core.LogDebug(message)
    if PNC.Runtime and PNC.Runtime.debugEnabled then
        Core.Log("DEBUG", message)
    end
end

function Core.IsRecordDebugEnabled(record)
    -- Global debug controls global diagnostics and overlays. Record logs are
    -- intentionally opt-in so enabling the developer UI does not make every
    -- active NPC flood the same console stream.
    return record and record.runtime and record.runtime.debug == true or false
end

function Core.LogRecordDebug(record, message)
    if Core.IsRecordDebugEnabled(record) then
        Core.Log("DEBUG", message)
    end
end

require "PNC/Core/Base/PNC_WorldClock"
