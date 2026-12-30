-- WorkService scheduler composition root.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

PNC = PNC or {}
PNC.WorkService = PNC.WorkService or {}
PNC.WorkService.Internal = PNC.WorkService.Internal or {}

require "PNC/Production/WorkService/PNC_WorkService_Scheduler_Orders"
require "PNC/Production/WorkService/PNC_WorkService_Scheduler_Pump"

local Service = PNC.WorkService
local Internal = Service.Internal

function Service.Tick(at)
    return Internal.Tick(at)
end

if not Service.TickHookRegistered then
    local TickRegistry = PNC.Server and PNC.Server.TickRegistry
        or require "PNC/Server/Server/PNC_Server_TickRegistry"
    if TickRegistry and type(TickRegistry.Register) == "function" then
        TickRegistry.Register("work_service", {
            phase = "prepare",
            priority = 40,
            pump = function(at) Service.Tick(at) end,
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
            tickBus.Subscribe("pnc.server.work_service", function() Service.Tick() end, { priority = 118 })
            Service.TickHookRegistered = true
        end
    end
end

return Service
