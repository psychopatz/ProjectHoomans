-- Stable idle behavior for colonists assigned to remain at their settlement.

PNC = PNC or {}
PNC.BehaviorAtHome = PNC.BehaviorAtHome or {}

local AtHome = PNC.BehaviorAtHome
local Common = PNC.BehaviorCommon
local Animation = PNC.Animation
local Const = PNC.Const

local function normalize(_, spec)
    spec = type(spec) == "table" and spec or {}
    return {
        kind = "colony_home",
        baseId = tostring(spec.baseId or ""),
        x = tonumber(spec.x),
        y = tonumber(spec.y),
        z = tonumber(spec.z) or 0,
        radius = math.max(1, tonumber(spec.radius) or 3),
        hasSlot = spec.hasSlot == true and true or nil,
        homeZoneId = spec.homeZoneId ~= nil and tostring(spec.homeZoneId) or nil,
        stockpileNodeId = spec.stockpileNodeId ~= nil
            and tostring(spec.stockpileNodeId) or nil,
        stopDistance = math.max(0.35, tonumber(spec.stopDistance) or 0.75),
    }
end

local function pickOrganicStrollSlot(record, order)
    local analyzer = PNC.InteriorSlotAnalyzer
    local baseService = PNC.BaseService
    local zones = require "PsychopatzCore/World/PC_ZoneRegistry"
    if not analyzer or type(analyzer.AnalyzeRegion) ~= "function"
        or not baseService or type(baseService.Get) ~= "function"
    then
        return nil
    end
    local base = baseService.Get(order.baseId)
    if not base then return nil end
    local livingRegion = PNC.RoomZoneService
        and PNC.RoomZoneService.GetRegion
        and PNC.RoomZoneService.GetRegion(base, "living_room") or nil
    local zone = base.baseZoneId and zones.get(base.baseZoneId) or nil
    local region = livingRegion or (zone and zone.geometry) or nil
    if not region then return nil end
    local slots = analyzer.AnalyzeRegion(region, {
        cacheKey = livingRegion
            and ("room:" .. tostring(base.id) .. ":living_room")
            or ("base_zone:" .. tostring(base.id)),
        revision = base.revision or (zone and zone.revision) or 0,
        z = tonumber(record.z),
    })
    if type(slots) ~= "table" or #slots < 2 then return nil end
    local now = PNC.Core and PNC.Core.Now and PNC.Core.Now() or 0
    local seed = math.floor(now / 1000)
    local id = tostring(record.id or "")
    for i = 1, #id do
        seed = (seed + (string.byte(id, i) or 0) * i) % 2147483647
    end
    local picked = slots[(seed % #slots) + 1]
    if not picked then return nil end
    return picked.x + 0.5, picked.y + 0.5, picked.z or tonumber(record.z) or 0
end

function AtHome.Tick(record, zombie)
    local order = record.orderSpec or {}
    local anchorX = tonumber(order.x) or record.anchorX or record.x
    local anchorY = tonumber(order.y) or record.anchorY or record.y
    local anchorZ = tonumber(order.z) or record.anchorZ or record.z or 0
    local radius = math.max(1, tonumber(order.radius)
        or tonumber(Const and Const.GUARD_ENGAGE_RADIUS)
        or tonumber(Const and Const.GUARD_RADIUS) or 3)
    -- Existing saves may still have a colony_home order anchored to the
    -- former stockpile point. Ask the authority-side home service to repair
    -- that anchor before this behavior freezes the actor in place. A repair
    -- creates the normal durable travel order, so the Travel behavior owns
    -- movement on the next tick for both live and abstract NPCs.
    local homeService = PNC.HomeDutyService
    if homeService and homeService.EnsureHomeAnchor then
        local repaired, repairState = homeService.EnsureHomeAnchor(
            record, order.baseId, "idle_home_anchor")
        if repaired and repairState == "RETURNING_HOME" then
            record.activeBehavior = "AtHome:returning"
            return true
        end
    end

    local px = zombie and zombie.getX and zombie:getX() or record.x
    local py = zombie and zombie.getY and zombie:getY() or record.y
    local slotStop = math.max(tonumber(order.stopDistance) or 0.75, 1.15)
    local distToAnchor = PNC.Core and PNC.Core.Distance
        and PNC.Core.Distance(px, py, anchorX, anchorY) or 0

    -- Walk into the assigned interior slot instead of freezing on the zone edge.
    if zombie and order.hasSlot == true and distToAnchor > slotStop then
        record.activeBehavior = "AtHome:settling"
        Common.ClearCombatTarget(record, "settling_at_home", zombie)
        Common.MoveRecord(
            record, zombie, anchorX, anchorY, anchorZ,
            "walk", tonumber(order.stopDistance) or 0.75, "home_interior_slot"
        )
        return true
    end

    -- Low-frequency organic stroll inside Living Room / Base Zone when idle.
    local now = PNC.Core and PNC.Core.Now and PNC.Core.Now() or 0
    local rt = record.runtime
    if zombie and rt and not rt.facilityActivity and not rt.workOrderId
        and not rt.taskLeaseId and not rt.animationScene
    then
        local tasking = PNC.Tasking
        if tasking and tasking.Events and type(tasking.Events.Emit) == "function" then
            local nextAmbientAt = tonumber(rt._nextHomeAmbientAt) or 0
            if now >= nextAmbientAt then
                local ambJitter = ((string.byte(tostring(record.id or "a"), 1) or 0) % 5) * 1000
                rt._nextHomeAmbientAt = now + 6000 + ambJitter
                tasking.Events.Emit("AMBIENT_OPPORTUNITY", {
                    npcId = record.id,
                    source = "BehaviorAtHome",
                    cause = "AMBIENT_OPPORTUNITY",
                })
            end
        end
        local nextStroll = tonumber(rt._nextHomeStrollAt) or 0
        if nextStroll == 0 then
            local jitter = ((string.byte(tostring(record.id or "a"), 1) or 0) % 15) * 1000
            rt._nextHomeStrollAt = now + 22000 + jitter
        elseif now >= nextStroll then
            local sx, sy, sz = pickOrganicStrollSlot(record, order)
            local jitter = ((now % 17) * 1000)
            rt._nextHomeStrollAt = now + 30000 + jitter
            if sx and sy and PNC.Core.Distance(px, py, sx, sy) > 1.5 then
                order.x, order.y, order.z = sx, sy, sz
                order.hasSlot = true
                record.activeBehavior = "AtHome:strolling"
                Common.MoveRecord(
                    record, zombie, sx, sy, sz,
                    "walk", 0.75, "home_organic_stroll"
                )
                return true
            end
        end
    end

    record.activeBehavior = "AtHome"
    if PNC.NavigationRouter and PNC.NavigationRouter.Clear then
        PNC.NavigationRouter.Clear(record)
    end
    Common.ClearCombatTarget(record, "at_home", zombie)
    Common.HaltMovement(record, zombie, "at_home")
    if zombie and Animation and Animation.Apply then
        Animation.Apply(zombie, record, "Idle")
    end
    return true
end

if PNC.OrderSystem and PNC.OrderSystem.RegisterNormalizer then
    PNC.OrderSystem.RegisterNormalizer("colony_home", normalize)
end
if PNC.JobSystem and PNC.JobSystem.RegisterOrder then
    PNC.JobSystem.RegisterOrder("colony_home", "AtHome")
end
if PNC.BehaviorRegistry and PNC.BehaviorRegistry.Register then
    PNC.BehaviorRegistry.Register("AtHome", AtHome.Tick)
end

return AtHome
