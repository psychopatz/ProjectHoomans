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

-- Canonical undirected edge token so bidirectional traffic through the same
-- doorway shares a single bottleneck queue regardless of crossing direction.
local function packPassageKey(coord, passage, z)
    local fx = passage and passage.fromX
    local fy = passage and passage.fromY
    local tx = passage and passage.toX
    local ty = passage and passage.toY
    if fx ~= nil and fy ~= nil and tx ~= nil and ty ~= nil then
        local ax = math.floor(tonumber(fx) or 0)
        local ay = math.floor(tonumber(fy) or 0)
        local bx = math.floor(tonumber(tx) or 0)
        local by = math.floor(tonumber(ty) or 0)
        local az = math.floor(tonumber(z) or 0)
        if ax > bx or (ax == bx and ay > by) then
            ax, bx = bx, ax
            ay, by = by, ay
        end
        return tostring(az) .. ":" .. tostring(ax) .. "," .. tostring(ay)
            .. "-" .. tostring(bx) .. "," .. tostring(by)
    end
    return coord and coord.PackTileKey(tx, ty, z)
        or packLocalTileKey(tx, ty, z)
end

local function isWaitSquareStandable(sq)
    if not sq then return false end
    if sq.isSolid and sq:isSolid() == true then return false end
    if sq.isSolidTrans and sq:isSolidTrans() == true then return false end
    if sq.hasFloor and sq:hasFloor() == false then return false end
    if sq.isFree and sq:isFree(false) == false then return false end
    return true
end

local function snapStandableWaitPoint(wx, wy, wz, fx, fy)
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell or type(cell.getGridSquare) ~= "function" then
        return wx, wy
    end
    local z = math.floor(tonumber(wz) or 0)
    if isWaitSquareStandable(cell:getGridSquare(math.floor(wx), math.floor(wy), z)) then
        return wx, wy
    end
    local ix, iy = math.floor(tonumber(fx) or wx), math.floor(tonumber(fy) or wy)
    if isWaitSquareStandable(cell:getGridSquare(ix, iy, z)) then
        return ix + 0.5, iy + 0.5
    end
    local dirs = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
    for i = 1, 4 do
        local nx, ny = ix + dirs[i][1], iy + dirs[i][2]
        if isWaitSquareStandable(cell:getGridSquare(nx, ny, z)) then
            return nx + 0.5, ny + 0.5
        end
    end
    return wx, wy
end

function GroupNav.AcquirePassageSlot(record, body, passage, now)
    if not record or not passage or passage.toX == nil or passage.toY == nil then
        return true, nil
    end
    now = tonumber(now) or (PNC.Core and PNC.Core.Now and PNC.Core.Now()) or 0
    local coord = Internal.GetCoordinator()
    local z = tonumber(passage.toZ) or (body and body:getZ()) or 0
    local tileKey = packPassageKey(coord, passage, z)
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
    local wz = tonumber(passage.fromZ) or z
    local waitX, waitY = snapStandableWaitPoint(
        fx + 0.5 + ux * offset,
        fy + 0.5 + uy * offset,
        wz,
        fx,
        fy
    )
    return false, {
        x = waitX,
        y = waitY,
        z = wz,
        queuePos = queuePos,
        holderId = holderId,
    }
end

function GroupNav.ReleasePassageSlot(record, passage)
    if not record then return false end
    local coord = Internal.GetCoordinator()
    local key = record.runtime and record.runtime.heldBottleneckKey or nil
    if key == nil and passage and passage.toX and passage.toY then
        key = packPassageKey(coord, passage, passage.toZ or 0)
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
    local coord = Internal.GetCoordinator()
    local key = record and record.runtime and record.runtime.groupNavKey or nil
    local group = coord and key and coord.Get and coord.Get(key) or nil
    local staggerKey = tostring(key or "") .. ":"
        .. tostring(group and group.planRevision or 0)
    local runtime = record.runtime
    if runtime.collectiveStaggerKey ~= staggerKey
        or not runtime.collectiveStaggerStartAt
    then
        runtime.collectiveStaggerKey = staggerKey
        runtime.collectiveStaggerStartAt = tonumber(now) or 0
    end
    return (tonumber(now) or 0) >= (runtime.collectiveStaggerStartAt + delay)
end

function Internal.ResetFormationTokens()
    localTokens = {}
end
