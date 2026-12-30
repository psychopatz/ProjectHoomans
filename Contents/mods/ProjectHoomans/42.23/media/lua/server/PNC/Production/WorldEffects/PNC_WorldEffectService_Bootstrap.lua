-- Durable work-order provider and event-hook composition.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local Service = PNC.WorldEffectService
local Internal = Service.Internal
local Repository = Internal.Repository or PNC.WorkRepository
local now = Internal.Now
local pointKey = Internal.PointKey

-- Work orders keep their existing durable worldEffect field for compatibility.
-- Lumber and future multi-effect domains can use a list or a domain-owned
-- record through another provider without creating a second retry loop.
Service.RegisterProvider("WORK_ORDER", {
    List = function()
        if Repository and type(Repository.Load) == "function" then
            Repository.Load()
        end
        local output = {}
        for _, order in pairs(Repository and Repository.State
            and Repository.State.byId or {}) do
            if type(order) == "table"
                and (type(order.worldEffect) == "table"
                    or type(order.worldEffects) == "table")
            then output[#output + 1] = order end
        end
        return output
    end,
    GetOwnerID = function(order) return order and order.id end,
    GetEffects = function(order)
        local output = {}
        if type(order and order.worldEffect) == "table" then
            output[#output + 1] = order.worldEffect
        end
        for _, effect in ipairs(order and order.worldEffects or {}) do
            if type(effect) == "table" then output[#output + 1] = effect end
        end
        return output
    end,
    IsPending = function(order, effect)
        if not order or order.status ~= "WORLD_EFFECT_PENDING" then
            return false
        end
        local state = tostring(effect and effect.state or "PENDING")
        return state ~= "APPLIED" and state ~= "CANCELLED"
            and state ~= "CONFLICT" and state ~= "FAILED"
            and state ~= "TERMINAL_DROP"
    end,
    PruneEffect = function(order, effect)
        if type(order) ~= "table" or type(effect) ~= "table" then
            return false
        end
        local removed = false
        if order.worldEffect == effect then
            order.worldEffect = nil
            removed = true
        end
        if type(order.worldEffects) == "table" then
            for index = #order.worldEffects, 1, -1 do
                if order.worldEffects[index] == effect then
                    table.remove(order.worldEffects, index)
                    removed = true
                end
            end
            if #order.worldEffects == 0 then
                order.worldEffects = nil
            end
        end
        if removed and Repository and type(Repository.MarkDirty) == "function" then
            Repository.MarkDirty()
        end
        return removed
    end,
})

if Events and Events.LoadGridsquare and not Service.LoadSquareHookRegistered then
    Events.LoadGridsquare.Add(function(square)
        if not square then return end
        local x = square.getX and square:getX() or square.x
        local y = square.getY and square:getY() or square.y
        local z = square.getZ and square:getZ() or square.z or 0
        if x ~= nil and y ~= nil then
            -- O(1) dirty-chunk marking: coalesces up to 64 LoadGridsquare
            -- events per 8x8 chunk and drains bounded at <= 4 effects/tick on
            -- the server finish phase.
            Service.MarkChunkDirty(x, y)
            if PNC.WorkBlackboard
                and type(PNC.WorkBlackboard.MarkChunkLoaded) == "function"
            then
                PNC.WorkBlackboard.MarkChunkLoaded(x, y, z)
            end
        end
    end)
    Service.LoadSquareHookRegistered = true
end

if not Service.TickHookRegistered then
    local TickRegistry = PNC.Server and PNC.Server.TickRegistry
        or require "PNC/Server/Server/PNC_Server_TickRegistry"
    if TickRegistry and type(TickRegistry.Register) == "function" then
        TickRegistry.Register("world_effects", {
            phase = "finish",
            priority = 70,
            pump = function() Service.Pump() end,
        })
        Service.TickHookRegistered = true
    else
        local tickBus = PsychopatzCore and PsychopatzCore.TickBus or nil
        if not tickBus then
            local ok, mod = pcall(require, "PsychopatzCore/Events/PC_TickBus")
            tickBus = (PsychopatzCore and PsychopatzCore.TickBus)
                or (ok and type(mod) == "table" and mod.TickBus) or nil
        end
        if tickBus and type(tickBus.Subscribe) == "function" then
            tickBus.Subscribe("pnc.server.world_effects", function() Service.Pump() end, { priority = 122 })
            Service.TickHookRegistered = true
        end
    end
end
