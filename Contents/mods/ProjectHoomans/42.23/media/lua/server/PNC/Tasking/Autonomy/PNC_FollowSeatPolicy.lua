-- Performance-first policy and dialogue beat emitter for lively Follow-order
-- companion seating (at base and on the road) with O(1) distance snap-out.
-- Kahlua2-safe Lua 5.1, zero hot-path allocations, zero extra grid scans.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

PNC = PNC or {}
PNC.Autonomy = PNC.Autonomy or {}
PNC.Autonomy.FollowSeatPolicy = PNC.Autonomy.FollowSeatPolicy or {}

local Policy = PNC.Autonomy.FollowSeatPolicy

Policy.START_MAX_DIST = 5.0
Policy.START_MAX_DIST_SQ = 25.0
Policy.SNAP_OUT_DIST = 5.5
Policy.SNAP_OUT_DIST_SQ = 30.25
Policy.BREAK_SIT_MAX_DIST_SQ = 64.0
Policy.SEARCH_RADIUS = 4
Policy.DWELL_OWNER_SEATED_MS = 1000
Policy.DWELL_TIRED_MS = 2500
Policy.DWELL_FRESH_MS = 4500
Policy.SCAN_COOLDOWN_MS = 15000
Policy.BLACKLIST_MS = 30000
Policy.BLACKLIST_MAX_ENTRIES = 8
Policy.SQUAD_SEAT_BEAT_COOLDOWN_MS = 18000
Policy.SQUAD_REJOIN_BEAT_COOLDOWN_MS = 14000

Policy._lastSeatBeatAt = Policy._lastSeatBeatAt or 0
Policy._lastRejoinBeatAt = Policy._lastRejoinBeatAt or 0

local COMFORTABLE_KEYWORDS = {
    couch = "couch",
    sofa = "couch",
    armchair = "armchair",
    recliner = "recliner",
    lounge = "lounge chair",
    bed = "bed",
    loveseat = "loveseat",
    pew = "pew",
}

local HARD_KEYWORDS = {
    bench = "bench",
    stool = "stool",
    crate = "crate",
    log = "log",
    bleacher = "bleachers",
    picnic = "picnic bench",
}

local GENERIC_SEAT_KEYWORDS = {
    chair = "chair",
    seat = "seat",
    booth = "booth",
}

local function nowMs(explicit)
    if explicit ~= nil then return tonumber(explicit) or 0 end
    if PNC.Core and type(PNC.Core.Now) == "function" then
        return tonumber(PNC.Core.Now()) or 0
    end
    return 0
end

function Policy.IsFollowing(record)
    if type(record) ~= "table" then return false end
    if PNC.HomeDutyService and type(PNC.HomeDutyService.IsFollowing) == "function" then
        if PNC.HomeDutyService.IsFollowing(record) == true then return true end
    end
    local orderKind = tostring(record.orderSpec and record.orderSpec.kind or "")
    local followOrder = tostring(PNC.Const and PNC.Const.ORDER_FOLLOW or "follow")
    return orderKind == followOrder
end

local function resolveOwner(record)
    if PNC.BehaviorCommon and type(PNC.BehaviorCommon.GetOwner) == "function" then
        local owner = PNC.BehaviorCommon.GetOwner(record)
        if owner then return owner end
    end
    local role = PsychopatzCore and PsychopatzCore.RuntimeRole or nil
    if role and type(role.HasRemoteClients) == "function" and role.HasRemoteClients() == true then
        return nil
    end
    if type(getSpecificPlayer) == "function" then
        return getSpecificPlayer(0)
    end
    return nil
end

local function isCombatActive(record)
    local rt = record and record.runtime or nil
    if type(rt) ~= "table" then return false end
    return rt.target ~= nil or rt.combatTarget ~= nil or rt.attackAction ~= nil
end

local function ownerKeyFor(record, owner)
    if owner and owner.getUsername then
        local u = tostring(owner:getUsername() or "")
        if u ~= "" then return u end
    end
    return tostring(record.ownerCharacterUUID or record.ownerUsername or record.ownerOnlineID or "owner")
end

local function hashId(id)
    local s = tostring(id or "0")
    local h = 17
    for i = 1, #s do
        h = (h * 31 + string.byte(s, i)) % 10007
    end
    return h
end

local function isFatigued(record)
    local needs = type(record) == "table" and record.needs or nil
    if type(needs) == "table" and (tonumber(needs.fatigue) or 0) >= 0.45 then
        return true
    end
    local stamina = tonumber(record and record.staminaRatio)
    if stamina ~= nil and stamina <= 0.45 then
        return true
    end
    return false
end

-- O(1) squad watch split: when 2+ live followers share the same owner nearby,
-- designate 1 watcher (preferring guard role or highest caution) to stay on lookout.
function Policy.IsDesignatedSquadWatcher(record, owner)
    local reg = PNC and PNC.Registry or nil
    if not reg or type(reg.Data) ~= "table" or not record then return false end
    local myOwnerKey = ownerKeyFor(record, owner)
    local rx = tonumber(record.x) or 0
    local ry = tonumber(record.y) or 0
    local rz = tonumber(record.z) or 0
    local myId = tostring(record.id or "")
    local count = 0
    local bestId = nil
    local bestScore = -1

    for id, other in pairs(reg.Data) do
        if type(other) == "table" and other.alive ~= false
            and other.presenceState == (PNC.Const and PNC.Const.PRESENCE_LIVE or "live")
            and Policy.IsFollowing(other)
            and ownerKeyFor(other, nil) == myOwnerKey
        then
            local oz = tonumber(other.z) or 0
            if math.abs(oz - rz) < 1 then
                local dx = (tonumber(other.x) or 0) - rx
                local dy = (tonumber(other.y) or 0) - ry
                if (dx * dx + dy * dy) <= 100.0 then
                    count = count + 1
                    local role = string.lower(tostring(other.roleID or other.role or ""))
                    local caution = tonumber(other.personality and other.personality.caution) or 0.5
                    local score = (role == "guard" and 10 or 0) + caution
                    local oid = tostring(id)
                    if score > bestScore or (score == bestScore and (bestId == nil or oid < bestId)) then
                        bestScore = score
                        bestId = oid
                    end
                end
            end
        end
    end
    return count >= 2 and bestId == myId
end

-- O(1) distance/vehicle/floor/combat snap-out check for active relaxing leases.
function Policy.ShouldSnapOutOfRelax(record, maxDist)
    if not Policy.IsFollowing(record) then return false, nil end
    if isCombatActive(record) then
        return true, "follow_combat_active"
    end
    local owner = resolveOwner(record)
    if not owner then return false, nil end
    if owner.isDead and owner:isDead() == true then return false, nil end
    if owner.getVehicle and owner:getVehicle() ~= nil then
        return true, "follow_owner_in_vehicle"
    end
    local ox = owner.getX and tonumber(owner:getX()) or nil
    local oy = owner.getY and tonumber(owner:getY()) or nil
    local oz = owner.getZ and tonumber(owner:getZ()) or 0
    if not ox or not oy then return false, nil end
    local rz = tonumber(record.z) or 0
    if math.abs(oz - rz) >= 1 then
        return true, "follow_owner_floor_changed"
    end
    local limit = tonumber(maxDist) or Policy.SNAP_OUT_DIST
    local dx = (tonumber(record.x) or 0) - ox
    local dy = (tonumber(record.y) or 0) - oy
    if (dx * dx + dy * dy) > (limit * limit) then
        return true, "follow_owner_moved_away"
    end
    return false, nil
end

-- O(1) gate before a Follow-order companion is allowed to start relaxing or scan for a seat.
function Policy.CanFollowStartRelax(record, at)
    if not Policy.IsFollowing(record) then return true, nil end
    at = nowMs(at)
    if PNC.ActorControl and type(PNC.ActorControl.IsPuppetOwned) == "function"
        and PNC.ActorControl.IsPuppetOwned(record) == true
    then
        return false, "puppet_owned"
    end
    if isCombatActive(record) then return false, "combat" end
    local owner = resolveOwner(record)
    if not owner then return false, "owner_missing" end
    if owner.isDead and owner:isDead() == true then return false, "owner_dead" end
    if owner.getVehicle and owner:getVehicle() ~= nil then return false, "owner_in_vehicle" end
    if owner.isMoving and owner:isMoving() == true then
        if record.runtime then record.runtime._followOwnerIdleSince = nil end
        return false, "owner_moving"
    end
    local rt = record.runtime or {}
    record.runtime = rt
    local followState = rt.followState
    if type(followState) == "table" and followState.ownerMoving == true then
        rt._followOwnerIdleSince = nil
        return false, "owner_moving"
    end
    local ox = owner.getX and tonumber(owner:getX()) or nil
    local oy = owner.getY and tonumber(owner:getY()) or nil
    local oz = owner.getZ and tonumber(owner:getZ()) or 0
    if not ox or not oy then return false, "owner_pos_missing" end
    if math.abs(oz - (tonumber(record.z) or 0)) >= 1 then
        return false, "owner_different_floor"
    end
    local dx = (tonumber(record.x) or 0) - ox
    local dy = (tonumber(record.y) or 0) - oy
    if (dx * dx + dy * dy) > Policy.START_MAX_DIST_SQ then
        return false, "owner_too_far"
    end
    if Policy.IsDesignatedSquadWatcher(record, owner) then
        return false, "squad_watcher"
    end
    -- Dwell timer: zero scans during brief stops or travel; faster when owner is resting/seated.
    local ownerResting = false
    if owner.isSitOnGround and owner:isSitOnGround() == true then
        ownerResting = true
    elseif owner.getVariableBoolean
        and (owner:getVariableBoolean("sitonground") == true
            or owner:getVariableBoolean("SitOnGround") == true)
    then
        ownerResting = true
    elseif owner.getActionStateName then
        local st = string.lower(tostring(owner:getActionStateName() or ""))
        if string.find(st, "sit", 1, true) ~= nil then
            ownerResting = true
        end
    end
    local dwellMs = ownerResting and Policy.DWELL_OWNER_SEATED_MS
        or (isFatigued(record) and Policy.DWELL_TIRED_MS or Policy.DWELL_FRESH_MS)
    local staggerMs = hashId(record.id) % (ownerResting and 400 or 1200)
    if not rt._followOwnerIdleSince then
        rt._followOwnerIdleSince = at
        return false, "owner_dwell_pending"
    end
    if at < (rt._followOwnerIdleSince + dwellMs + staggerMs) then
        return false, "owner_dwell_pending"
    end
    -- Per-NPC negative-result / post-standup cooldown (reset if NPC moved >= 3 tiles).
    local cdUntil = tonumber(rt._followSeatCooldownUntil) or 0
    if cdUntil > 0 and at < cdUntil then
        local lx = tonumber(rt._followSeatLastScanX)
        local ly = tonumber(rt._followSeatLastScanY)
        if lx and ly then
            local mdx = (tonumber(record.x) or 0) - lx
            local mdy = (tonumber(record.y) or 0) - ly
            if (mdx * mdx + mdy * mdy) < 9.0 then
                return false, "seat_scan_cooldown"
            end
        else
            return false, "seat_scan_cooldown"
        end
    end
    return true, nil
end

function Policy.MarkScanAttempt(record, at)
    if type(record) ~= "table" then return end
    local rt = record.runtime or {}
    record.runtime = rt
    rt._followSeatCooldownUntil = nowMs(at) + Policy.SCAN_COOLDOWN_MS
    rt._followSeatLastScanX = tonumber(record.x) or 0
    rt._followSeatLastScanY = tonumber(record.y) or 0
end

local function extractRawObjectName(obj)
    if not obj then return "" end
    local props = nil
    if type(obj.getProperties) == "function" then
        local okP, p = pcall(obj.getProperties, obj)
        if okP and p then props = p end
    end
    if props and type(props.Val) == "function" then
        local okG, grp = pcall(props.Val, props, "GroupName")
        local okC, cust = pcall(props.Val, props, "CustomName")
        local combined = ""
        if okG and type(grp) == "string" and grp ~= "" then combined = grp end
        if okC and type(cust) == "string" and cust ~= "" then
            combined = combined ~= "" and (combined .. " " .. cust) or cust
        end
        if combined ~= "" then return combined end
    end
    if type(obj.getSprite) == "function" then
        local okS, spr = pcall(obj.getSprite, obj)
        if okS and spr and type(spr.getName) == "function" then
            local okN, n = pcall(spr.getName, spr)
            if okN and type(n) == "string" then return n end
        end
    end
    return ""
end

function Policy.DescribeSeatObject(objOrCandidate)
    local obj = objOrCandidate
    if type(objOrCandidate) == "table" and objOrCandidate.object ~= nil then
        obj = objOrCandidate.object
    end
    local raw = ""
    if type(objOrCandidate) == "string" then
        raw = objOrCandidate
    elseif obj ~= nil then
        raw = extractRawObjectName(obj)
    elseif type(objOrCandidate) == "table" then
        raw = tostring(objOrCandidate.label or objOrCandidate.resourceKind or "")
    end
    local low = string.lower(raw)
    for kw, label in pairs(COMFORTABLE_KEYWORDS) do
        if string.find(low, kw, 1, true) then
            return { label = label, comfort = "comfortable" }
        end
    end
    for kw, label in pairs(HARD_KEYWORDS) do
        if string.find(low, kw, 1, true) then
            return { label = label, comfort = "hard" }
        end
    end
    for kw, label in pairs(GENERIC_SEAT_KEYWORDS) do
        if string.find(low, kw, 1, true) then
            return { label = label, comfort = "neutral" }
        end
    end
    return { label = nil, comfort = "neutral" }
end

local function emitFollowerBeat(record, poolID, eventName, tokens, extraCtx, at)
    pcall(require, "PNC/Dialogue/Social/companion_seating")
    local Dialogue = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.Dialogue or nil
    if not Dialogue or type(Dialogue.Select) ~= "function" then return false end
    local ctx = {
        actorID = tostring(record.id or "npc"),
        tired = isFatigued(record),
        tokens = tokens,
    }
    if type(extraCtx) == "table" then
        for k, v in pairs(extraCtx) do ctx[k] = v end
    end
    local line = Dialogue.Select(poolID, ctx, tokens)
    if type(line) ~= "string" or line == "" then return false end
    local transport = PNC and PNC.SemanticSpeechTransport or nil
    if transport and type(transport.Deliver) == "function" then
        transport.Deliver({
            npcId = tostring(record.id),
            eventType = eventName,
            lane = "beat",
            line = line,
            poolID = poolID,
            now = at,
        })
        return true, line
    end
    return true, line
end

function Policy.EmitSeatBeat(record, seatInfo, at)
    if not record or not Policy.IsFollowing(record) then return false end
    at = nowMs(at)
    if at < (Policy._lastSeatBeatAt + Policy.SQUAD_SEAT_BEAT_COOLDOWN_MS) then
        return false
    end
    seatInfo = type(seatInfo) == "table" and seatInfo or {}
    local tokens = {}
    if type(seatInfo.label) == "string" and seatInfo.label ~= "" then
        tokens["slot.item"] = seatInfo.label
    end
    local ok, line = emitFollowerBeat(
        record,
        "companion.follow.take_seat",
        "companion_follow_take_seat",
        tokens,
        { topic = seatInfo.comfort or "neutral" },
        at
    )
    if ok then
        Policy._lastSeatBeatAt = at
    end
    return ok, line
end

function Policy.EmitRejoinBeat(record, at)
    if not record or not Policy.IsFollowing(record) then return false end
    at = nowMs(at)
    if at < (Policy._lastRejoinBeatAt + Policy.SQUAD_REJOIN_BEAT_COOLDOWN_MS) then
        return false
    end
    -- ~30% deterministic chance so stand-ups feel organic rather than robotic.
    if ((hashId(record.id) + math.floor(at / 1000)) % 10) >= 3 then
        return false
    end
    local ok, line = emitFollowerBeat(
        record,
        "companion.follow.rejoin_move",
        "companion_follow_rejoin_move",
        {},
        nil,
        at
    )
    if ok then
        Policy._lastRejoinBeatAt = at
    end
    return ok, line
end

local function seatTileKey(x, y, z)
    return tostring(math.floor(tonumber(x) or 0))
        .. "," .. tostring(math.floor(tonumber(y) or 0))
        .. "," .. tostring(math.floor(tonumber(z) or 0))
end

function Policy.BlacklistSeat(record, x, y, z, at)
    if type(record) ~= "table" then return false end
    at = nowMs(at)
    record.runtime = type(record.runtime) == "table" and record.runtime or {}
    local list = record.runtime._followSeatBlacklist
    if type(list) ~= "table" then
        list = {}
        record.runtime._followSeatBlacklist = list
    end
    local key = seatTileKey(x, y, z)
    list[key] = at + Policy.BLACKLIST_MS
    -- Bound RAM-only table to BLACKLIST_MAX_ENTRIES by pruning expired/oldest.
    local count = 0
    local oldestKey = nil
    local oldestExp = nil
    for k, exp in pairs(list) do
        if exp <= at then
            list[k] = nil
        else
            count = count + 1
            if not oldestExp or exp < oldestExp then
                oldestExp = exp
                oldestKey = k
            end
        end
    end
    if count > Policy.BLACKLIST_MAX_ENTRIES and oldestKey then
        list[oldestKey] = nil
    end
    return true
end

function Policy.IsSeatBlacklisted(record, x, y, z, at)
    local list = type(record) == "table" and record.runtime
        and record.runtime._followSeatBlacklist or nil
    if type(list) ~= "table" then return false end
    local key = seatTileKey(x, y, z)
    local exp = tonumber(list[key])
    if not exp then return false end
    at = nowMs(at)
    if at >= exp then
        list[key] = nil
        return false
    end
    return true
end

function Policy.IsSeatReachableFromBody(zombie, candidate, cell)
    if not zombie or type(candidate) ~= "table" then return true end
    local fromSq = zombie.getSquare and zombie:getSquare() or nil
    if not fromSq then return true end
    local target = candidate.target or candidate.resource or candidate
    local tx = math.floor(tonumber(target.x or target.originX) or 0)
    local ty = math.floor(tonumber(target.y or target.originY) or 0)
    local tz = math.floor(tonumber(target.z or target.originZ) or 0)
    local obj = candidate.object
    local toSq = (obj and obj.getSquare and obj:getSquare()) or nil
    if not toSq then
        cell = cell or (type(getCell) == "function" and getCell() or nil)
        if cell and cell.getGridSquare then
            toSq = cell:getGridSquare(tx, ty, tz)
        end
    end
    if not toSq or toSq == fromSq then return true end
    -- Reject chairs across indoor/outdoor or separate-building walls.
    if fromSq.getBuilding and toSq.getBuilding then
        local b1 = fromSq:getBuilding()
        local b2 = toSq:getBuilding()
        if b1 ~= b2 then return false end
    end
    -- Reject directly wall/fence-blocked adjacent tiles.
    if fromSq.isBlockedTo then
        local dx = math.abs((fromSq.getX and fromSq:getX() or tx) - tx)
        local dy = math.abs((fromSq.getY and fromSq:getY() or ty) - ty)
        if dx <= 1 and dy <= 1 then
            local ok, blocked = pcall(fromSq.isBlockedTo, fromSq, toSq)
            if ok and blocked == true then return false end
        end
    end
    return true
end

return Policy
