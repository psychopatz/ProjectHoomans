-- Puppet Opera authority runtime bootstrap.
--
-- This provider registers the already-composed public tick and command
-- entry points after every authority provider has loaded.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

PNC = PNC or {}
PNC.Choreography = PNC.Choreography or {}

local Opera = PNC.Choreography
local Authority = Opera.Authority or {}
Opera.Authority = Authority
local Const = PNC.Const or {}

local TickRegistry = PNC.Server and PNC.Server.TickRegistry
    or require "PNC/Server/Server/PNC_Server_TickRegistry"
if TickRegistry and type(TickRegistry.Register) == "function" then
    TickRegistry.Register("choreography", {
        phase = "prepare",
        priority = 10,
        pump = Authority.Pump,
    })
else
    local tickBus = PsychopatzCore and PsychopatzCore.TickBus or nil
    if not tickBus then
        local ok, mod = pcall(require, "PsychopatzCore/Events/PC_TickBus")
        tickBus = (PsychopatzCore and PsychopatzCore.TickBus)
            or (ok and type(mod) == "table" and mod.TickBus) or nil
    end
    if tickBus and type(tickBus.Subscribe) == "function" then
        tickBus.Subscribe("pnc.server.choreography_authority", Authority.Pump, { priority = 110 })
    end
end

if PNC.ServerCommandRouter and PNC.ServerCommandRouter.Register then
    PNC.ServerCommandRouter.Register(
        Const.CMD_CHOREOGRAPHY_REQUEST,
        function(player, args)
            return Authority.HandleRequest(player, args)
        end
    )
end

return Authority
