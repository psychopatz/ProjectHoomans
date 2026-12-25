-- Dirty/event-driven emergent AI flee-rescue and cowardice abandonment.
--
-- Zero per-tick world scans: rescue evaluation triggers strictly on
-- BehaviorFlee.StartFlee, ShockingReaction SmartFlee, and EnterIncapacitated.
-- Bounded resolve checks run on active unforced carries every 2.5s.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.CarryService = PNC.CarryService or {}

local CarryService = PNC.CarryService
local Policy = CarryService.Policy
    or require "PNC/Carry/PNC_CarryService_Policy"
local Runtime = CarryService.Runtime
    or require "PNC/Carry/PNC_CarryService_Runtime"

local FleeRescue = CarryService.FleeRescue or {}
CarryService.FleeRescue = FleeRescue

FleeRescue.RESCUE_SEARCH_RADIUS = 16
FleeRescue.MAX_SCAN_CANDIDATES = 12

local function nowMs(at)
    if at ~= nil then return tonumber(at) or 0 end
    return PNC.Core and PNC.Core.Now and tonumber(PNC.Core.Now()) or 0
end

local function queryNearbyNPCs(x, y, radius)
    if PNC.SpatialIndex and type(PNC.SpatialIndex.QueryNPCs) == "function" then
        local nearby = PNC.SpatialIndex.QueryNPCs(x, y, radius)
        return type(nearby) == "table" and nearby or {}
    end
    local out = {}
    if PNC.Registry and type(PNC.Registry.Data) == "table" then
        for _, rec in pairs(PNC.Registry.Data) do
            if type(rec) == "table" and rec.alive ~= false then
                out[#out + 1] = rec
            end
        end
    end
    return out
end

local function distSqRecords(a, b)
    if not a or not b then return math.huge end
    local ax = tonumber(a.x)
    local ay = tonumber(a.y)
    local az = tonumber(a.z) or 0
    local bx = tonumber(b.x)
    local by = tonumber(b.y)
    local bz = tonumber(b.z) or 0
    if not ax or not ay or not bx or not by then return math.huge end
    if math.abs(az - bz) >= 1 then return math.huge end
    local dx = ax - bx
    local dy = ay - by
    return dx * dx + dy * dy
end

local function buildThreatContext(carrierRecord, opts)
    opts = type(opts) == "table" and opts or {}
    local ctx = {
        panic = opts.panic,
        stress = opts.stress,
        threatCount = tonumber(opts.threatCount) or 0,
        nearestThreatDist = tonumber(opts.nearestThreatDist),
        threshold = opts.threshold,
        breakThreshold = opts.breakThreshold,
    }
    local tx = tonumber(opts.threatX)
    local ty = tonumber(opts.threatY)
    if tx == nil or ty == nil then
        local flee = carrierRecord and carrierRecord.fleeState or nil
        if type(flee) == "table" and flee.active == true then
            tx = tonumber(flee.threatX)
            ty = tonumber(flee.threatY)
        else
            local react = carrierRecord and carrierRecord.runtime
                and carrierRecord.runtime.reactionState or nil
            if type(react) == "table" then
                tx = tonumber(react.targetX)
                ty = tonumber(react.targetY)
            end
        end
    end
    if ctx.nearestThreatDist == nil and tx ~= nil and ty ~= nil
        and carrierRecord and carrierRecord.x ~= nil and carrierRecord.y ~= nil
    then
        local dx = (tonumber(carrierRecord.x) or 0) - tx
        local dy = (tonumber(carrierRecord.y) or 0) - ty
        ctx.nearestThreatDist = math.sqrt(dx * dx + dy * dy)
    end
    if ctx.nearestThreatDist == nil then
        ctx.nearestThreatDist = 12
    end
    if ctx.threatCount <= 0 and ctx.nearestThreatDist < 12 then
        ctx.threatCount = 1
    end
    return ctx
end

local function isActorFleeingOrUnderThreat(record)
    if type(record) ~= "table" then return false end
    if type(record.fleeState) == "table" and record.fleeState.active == true then
        return true
    end
    local react = record.runtime and record.runtime.reactionState or nil
    if type(react) == "table" and tostring(react.intent or "") == "SmartFlee" then
        return true
    end
    local now = nowMs()
    if record.runtime and (tonumber(record.runtime.inCombatUntil) or 0) > now then
        return true
    end
    return false
end

local function compareByScoreDesc(a, b)
    if a.score ~= b.score then return a.score > b.score end
    if a.distSq ~= b.distSq then return a.distSq < b.distSq end
    return tostring(a.record.id) < tostring(b.record.id)
end

local function sortList(list, cmp)
    if #list <= 1 then return end
    if PsychopatzCore and PsychopatzCore.Util and PsychopatzCore.Util.sort then
        PsychopatzCore.Util.sort(list, cmp)
    else
        PC_Util.sort(list, cmp)
    end
end

---Called when an NPC starts fleeing (BehaviorFlee.StartFlee or SmartFlee).
---Checks for a nearby unclaimed downed teammate and evaluates autonomous rescue.
function FleeRescue.ConsiderRescueForFleeingActor(carrierRecord, opts)
    if type(carrierRecord) ~= "table" or carrierRecord.alive == false then
        return false, "carrier_invalid"
    end
    local carrierId = tostring(carrierRecord.id or "")
    if carrierId == "" then return false, "carrier_id_missing" end
    if Runtime.GetByCarrier(carrierId) or Runtime.GetByTarget(carrierId) then
        return false, "carrier_busy"
    end
    local carrierBody = PNC.Registry and PNC.Registry.GetLiveZombie
        and PNC.Registry.GetLiveZombie(carrierId) or nil
    if not Policy.IsCarrierStanding(carrierRecord, carrierBody) then
        return false, "carrier_not_standing"
    end

    local cx = tonumber(carrierRecord.x)
    local cy = tonumber(carrierRecord.y)
    if not cx or not cy then return false, "carrier_position_missing" end

    local radius = tonumber(opts and opts.radius) or FleeRescue.RESCUE_SEARCH_RADIUS
    local maxSq = radius * radius
    local nearby = queryNearbyNPCs(cx, cy, radius)
    local threatCtx = buildThreatContext(carrierRecord, opts)
    local candidates = {}
    local limit = math.min(#nearby, FleeRescue.MAX_SCAN_CANDIDATES)
    for i = 1, limit do
        local candidate = nearby[i]
        if candidate and tostring(candidate.id or "") ~= carrierId
            and Policy.IsTargetIncapacitated(candidate)
            and not Runtime.GetByTarget(candidate.id)
            and Policy.IsAlliedPair(carrierRecord, candidate)
        then
            local dSq = distSqRecords(carrierRecord, candidate)
            if dSq <= maxSq then
                local willing, score = Policy.EvaluateRescueWillingness(
                    carrierRecord,
                    candidate,
                    threatCtx
                )
                if willing then
                    candidates[#candidates + 1] = {
                        record = candidate,
                        score = score,
                        distSq = dSq,
                    }
                end
            end
        end
    end
    if #candidates == 0 then return false, "no_willing_rescue_target" end

    sortList(candidates, compareByScoreDesc)
    for i = 1, #candidates do
        local target = candidates[i].record
        local ok, result = Runtime.StartNPCCarry(carrierId, target.id, {
            forced = false,
            source = "ai_flee_rescue",
        })
        if ok then
            return true, result
        end
    end
    return false, "rescue_start_failed"
end

---Called when an NPC enters incapacitation. Checks nearby fleeing/threatened
---allies so at most one willing rescuer claims and carries them.
function FleeRescue.ConsiderRescueForDownedActor(downedRecord, opts)
    if not Policy.IsTargetIncapacitated(downedRecord) then
        return false, "target_not_incapacitated"
    end
    local targetId = tostring(downedRecord.id or "")
    if targetId == "" or Runtime.GetByTarget(targetId) then
        return false, "target_already_carried"
    end
    local tx = tonumber(downedRecord.x)
    local ty = tonumber(downedRecord.y)
    if not tx or not ty then return false, "target_position_missing" end

    local radius = tonumber(opts and opts.radius) or FleeRescue.RESCUE_SEARCH_RADIUS
    local maxSq = radius * radius
    local nearby = queryNearbyNPCs(tx, ty, radius)
    local rescuers = {}
    local limit = math.min(#nearby, FleeRescue.MAX_SCAN_CANDIDATES)
    for i = 1, limit do
        local ally = nearby[i]
        local allyId = ally and tostring(ally.id or "") or ""
        if ally and allyId ~= "" and allyId ~= targetId
            and not Runtime.GetByCarrier(allyId)
            and not Runtime.GetByTarget(allyId)
            and isActorFleeingOrUnderThreat(ally)
            and Policy.IsAlliedPair(ally, downedRecord)
        then
            local allyBody = PNC.Registry and PNC.Registry.GetLiveZombie
                and PNC.Registry.GetLiveZombie(allyId) or nil
            if Policy.IsCarrierStanding(ally, allyBody) then
                local dSq = distSqRecords(ally, downedRecord)
                if dSq <= maxSq then
                    local threatCtx = buildThreatContext(ally, opts)
                    local willing, score = Policy.EvaluateRescueWillingness(
                        ally,
                        downedRecord,
                        threatCtx
                    )
                    if willing then
                        rescuers[#rescuers + 1] = {
                            record = ally,
                            score = score,
                            distSq = dSq,
                        }
                    end
                end
            end
        end
    end
    if #rescuers == 0 then return false, "no_willing_rescuer" end

    sortList(rescuers, compareByScoreDesc)
    for i = 1, #rescuers do
        local ally = rescuers[i].record
        local ok, result = Runtime.StartNPCCarry(ally.id, targetId, {
            forced = false,
            source = "ai_flee_rescue",
        })
        if ok then
            return true, result
        end
    end
    return false, "rescue_start_failed"
end

---Bounded mid-flee cowardice check called on active unforced carries every 2.5s.
function FleeRescue.TickActiveCarry(carry, carrierRecord, targetRecord, now, overrideThreatCtx)
    if not carry or carry.forced == true or carry.dropRequested == true then
        return false
    end
    now = nowMs(now)
    if now < (tonumber(carry.nextResolveCheckAt) or 0) then
        return false
    end
    carry.nextResolveCheckAt = now + Policy.RESOLVE_CHECK_INTERVAL_MS

    local threatCtx = type(overrideThreatCtx) == "table"
        and overrideThreatCtx
        or buildThreatContext(carrierRecord, nil)
    local shouldDrop = Policy.ShouldCowardiceAbandon(
        carrierRecord,
        targetRecord,
        threatCtx
    )
    if shouldDrop then
        Runtime.RequestDrop(carry.carrierId, "emergency", {
            reason = "cowardice_abandon",
        })
        return true
    end
    return false
end

---Called when a fleeing carrier reaches safe distance / completes flee.
---Gracefully lowers the carried teammate (recording rescue credit + waking medical care).
function FleeRescue.OnCarrierReachedSafety(carrierRecord, reason)
    if type(carrierRecord) ~= "table" or carrierRecord.id == nil then
        return false
    end
    local carry = Runtime.GetByCarrier(carrierRecord.id)
    if not carry or carry.forced == true or carry.dropRequested == true then
        return false
    end
    return Runtime.RequestDrop(carry.carrierId, "graceful", {
        reason = tostring(reason or "flee_safe_arrival"),
    })
end

return FleeRescue
