-- Unified Group Navigation: interior-safe formation slots & travel targets.

PNC = PNC or {}
PNC.GroupNavigationService = PNC.GroupNavigationService or {}
PNC.GroupNavigationService.Internal = PNC.GroupNavigationService.Internal or {}

local GroupNav = PNC.GroupNavigationService
local Internal = GroupNav.Internal

function Internal.ResolveFormationOffset(headingX, headingY, slotIndex)
    local idx = math.max(0, math.floor(tonumber(slotIndex) or 0))
    if idx == 0 then return 0, 0 end
    local len = math.sqrt((headingX * headingX) + (headingY * headingY))
    local fx = len > 0.001 and (headingX / len) or 0
    local fy = len > 0.001 and (headingY / len) or 1
    local rightX, rightY = -fy, fx
    local backX, backY = -fx, -fy
    local pairIndex = math.floor((idx - 1) / 2)
    local side = ((idx - 1) % 2 == 0) and -1 or 1
    local lateral = side * (1.2 + pairIndex * 0.3)
    local trailing = 1.6 + pairIndex * 0.9
    return (backX * trailing) + (rightX * lateral),
        (backY * trailing) + (rightY * lateral)
end

function GroupNav.ResolveInteriorSafeSlot(anchorX, anchorY, anchorZ, hx, hy, slotIndex, anchorSq)
    local ox, oy = Internal.ResolveFormationOffset(hx, hy, slotIndex)
    if ox == 0 and oy == 0 then
        return anchorX, anchorY, anchorZ, false
    end
    local sx, sy, sz = anchorX + ox, anchorY + oy, anchorZ
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell or type(cell.getGridSquare) ~= "function" then
        return sx, sy, sz, false
    end
    local slotSq = cell:getGridSquare(math.floor(sx), math.floor(sy), math.floor(sz))
    local tq = PNC.TraversalQuery
    if anchorSq and slotSq and tq and type(tq.AreSameInteriorContext) == "function" then
        if tq.AreSameInteriorContext(anchorSq, slotSq) == false then
            return anchorX, anchorY, anchorZ, true
        end
    end
    if anchorSq and slotSq then
        local ab = anchorSq.getBuilding and anchorSq:getBuilding() or nil
        local sb = slotSq.getBuilding and slotSq:getBuilding() or nil
        local ar = anchorSq.getRoom and anchorSq:getRoom() or nil
        local sr = slotSq.getRoom and slotSq:getRoom() or nil
        if ab ~= sb or (ab ~= nil and ar ~= sr) then
            return anchorX, anchorY, anchorZ, true
        end
    end
    if tq and type(tq.CanTraverseAt) == "function" then
        if tq.CanTraverseAt(sx, sy, sz, cell) ~= true then
            return anchorX, anchorY, anchorZ, true
        end
    end
    return sx, sy, sz, false
end

function GroupNav.ResolveTravelTarget(record, zombie, target, _now)
    if not target then return nil end
    local moveX, moveY, moveZ = target.x, target.y, target.z
    local stopDist = target.stopDistance
    if not GroupNav.IsCollectiveAllowed(record, "travel") then
        return moveX, moveY, moveZ, stopDist
    end
    local leaderBody = nil
    local slot = 0
    local convoys = PNC.Travel and PNC.Travel.Convoys or nil
    if convoys and type(convoys.GetLiveLeader) == "function" then
        local _, lb = convoys.GetLiveLeader(record)
        leaderBody = lb
        slot = tonumber(record.travel and record.travel.convoySlot) or 1
        if slot > 0 then slot = slot - 1 end
    end
    if not leaderBody and record.runtime and record.runtime.groupNavKey then
        local coord = Internal.GetCoordinator()
        local group = coord and coord.Get(record.runtime.groupNavKey) or nil
        local m = group and group.members[tostring(record.id)] or nil
        local sub = m and group.subgroups[m.subgroupId] or nil
        if sub and sub.leaderId and sub.leaderId ~= tostring(record.id) then
            local reg = PNC.Registry
            leaderBody = reg and reg.GetLiveZombie and reg.GetLiveZombie(sub.leaderId) or nil
            slot = m.slotIndex or 1
        end
    end
    if not leaderBody or not leaderBody.getX or not leaderBody.getY then
        return moveX, moveY, moveZ, stopDist
    end
    local lx, ly = leaderBody:getX(), leaderBody:getY()
    local lz = leaderBody.getZ and leaderBody:getZ() or target.z
    local bx = zombie and zombie.getX and zombie:getX() or record.x
    local by = zombie and zombie.getY and zombie:getY() or record.y
    local dSq = ((lx - bx) * (lx - bx)) + ((ly - by) * (ly - by))
    if dSq <= 100 and dSq >= 4 then
        local fwd = leaderBody.getForwardDirection and leaderBody:getForwardDirection() or nil
        local hx = fwd and tonumber(fwd:getX()) or (target.x - lx)
        local hy = fwd and tonumber(fwd:getY()) or (target.y - ly)
        local anchorSq = leaderBody.getSquare and leaderBody:getSquare() or nil
        local sx, sy, sz, collapsed = GroupNav.ResolveInteriorSafeSlot(
            lx, ly, lz, hx, hy, math.max(1, slot), anchorSq
        )
        return sx, sy, sz, collapsed and 1.2 or 1.5
    end
    return moveX, moveY, moveZ, stopDist
end
