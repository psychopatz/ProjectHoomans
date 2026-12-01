-- Unified Group Navigation: doorway/fence bottleneck reservation and native stagger.

PNC = PNC or {}
PNC.GroupNavigationService = PNC.GroupNavigationService or {}
PNC.GroupNavigationService.Internal = PNC.GroupNavigationService.Internal or {}

local GroupNav = PNC.GroupNavigationService
local Internal = GroupNav.Internal

local STAGGER_MS_PER_SLOT = 100
local LOCAL_PACK_OFFSET = 32768
local LOCAL_PACK_STRIDE = 65536
local localTokens = {}

local function packLocalTileKey(x, y, z)
    local ix = math.floor(tonumber(x) or 0) + LOCAL_PACK_OFFSET
    local iy = math.floor(tonumber(y) or 0) + LOCAL_PACK_OFFSET
    local iz = math.max(0, math.min(15, math.floor(tonumber(z) or 0) + 4))
    return ((ix * LOCAL_PACK_STRIDE) + iy) * 16 + iz
end

function GroupNav.AcquirePassageSlot(record, body, passage, now)
    if not record or not passage or passage.toX == nil or passage.toY == nil then
        return true, nil
    end
    now = tonumber(now) or (PNC.Core and PNC.Core.Now and PNC.Core.Now()) or 0
    local coord = Internal.GetCoordinator()
    local z = tonumber(passage.toZ) or (body and body:getZ()) or 0
    local tileKey = coord and coord.PackTileKey(passage.toX, passage.toY, z)
        or packLocalTileKey(passage.toX, passage.toY, z)
    local groupSize = 4
    if coord and record.runtime and record.runtime.groupNavKey then
        local g = coord.Get(record.runtime.groupNavKey)
        if g and g.memberOrder then groupSize = math.max(1, #g.memberOrder) end
    end
    local granted, queuePos, holderId
    if coord and coord.AcquireBottleneckToken then
        granted, queuePos, holderId = coord.AcquireBottleneckToken(
            tileKey, record.id, now, groupSize
        )
    else
        local q = localTokens[tileKey] or {}
        localTokens[tileKey] = q
        for i = #q, 1, -1 do
            if now >= q[i].expiresAt then table.remove(q, i) end
        end
        local found = false
        for i = 1, #q do
            if q[i].id == tostring(record.id) then
                q[i].expiresAt = now + 2500
                found = true
                queuePos = i
                break
            end
        end
        if not found then
            q[#q + 1] = { id = tostring(record.id), expiresAt = now + 2500 }
            queuePos = #q
        end
        granted = q[1] and q[1].id == tostring(record.id)
        holderId = q[1] and q[1].id or nil
    end
    record.runtime = record.runtime or {}
    if granted then
        record.runtime.heldBottleneckKey = tileKey
        return true, nil
    end
    local fx = tonumber(passage.fromX) or (body and body:getX()) or passage.toX
    local fy = tonumber(passage.fromY) or (body and body:getY()) or passage.toY
    local bx, by = fx - passage.toX, fy - passage.toY
    local blen = math.sqrt((bx * bx) + (by * by))
    local ux = blen > 0.01 and (bx / blen) or -1
    local uy = blen > 0.01 and (by / blen) or 0
    local offset = 1.5 + math.min(1.5, math.max(0, (tonumber(queuePos) or 2) - 2) * 0.6)
    return false, {
        x = fx + 0.5 + ux * offset,
        y = fy + 0.5 + uy * offset,
        z = tonumber(passage.fromZ) or z,
        queuePos = queuePos,
        holderId = holderId,
    }
end

function GroupNav.ReleasePassageSlot(record, passage)
    if not record then return false end
    local coord = Internal.GetCoordinator()
    local key = record.runtime and record.runtime.heldBottleneckKey or nil
    if key == nil and passage and passage.toX and passage.toY then
        key = coord and coord.PackTileKey(passage.toX, passage.toY, passage.toZ or 0)
            or packLocalTileKey(passage.toX, passage.toY, passage.toZ or 0)
    end
    if record.runtime then record.runtime.heldBottleneckKey = nil end
    if key == nil then return false end
    if coord and coord.ReleaseBottleneckToken then
        return coord.ReleaseBottleneckToken(key, record.id)
    end
    local q = localTokens[key]
    if not q then return false end
    for i = #q, 1, -1 do
        if q[i].id == tostring(record.id) then table.remove(q, i) end
    end
    return true
end

function GroupNav.GetNativeSubmitDelayMs(record)
    local coord = Internal.GetCoordinator()
    local key = record and record.runtime and record.runtime.groupNavKey or nil
    if not coord or not key then return 0 end
    local group = coord.Get(key)
    local m = group and group.members[tostring(record.id)] or nil
    if not m or (tonumber(m.slotIndex) or 0) <= 0 then return 0 end
    return m.slotIndex * STAGGER_MS_PER_SLOT
end

function GroupNav.CanSubmitNativePath(record, now)
    if not GroupNav.IsCollectiveAllowed(record, nil) then return true end
    local delay = GroupNav.GetNativeSubmitDelayMs(record)
    if delay <= 0 then return true end
    local runtime = record.runtime
    if not runtime.collectiveStaggerStartAt then
        runtime.collectiveStaggerStartAt = tonumber(now) or 0
    end
    return (tonumber(now) or 0) >= (runtime.collectiveStaggerStartAt + delay)
end

function Internal.ResetFormationTokens()
    localTokens = {}
end
