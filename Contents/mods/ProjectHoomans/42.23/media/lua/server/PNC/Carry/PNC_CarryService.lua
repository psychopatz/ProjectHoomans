-- Composition root & public facade for PNC.CarryService.
--
-- Single server-authoritative gameplay pipeline for Player->NPC,
-- Player->Companion Order, and Autonomous AI Flee-Rescue carry built
-- directly on Puppet Opera (PNC.Choreography.Authority).

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

PNC = PNC or {}
PNC.CarryService = PNC.CarryService or {}

local CarryService = PNC.CarryService
local Const = PNC.Const or {}

local Policy = require "PNC/Carry/PNC_CarryService_Policy"
local Runtime = require "PNC/Carry/PNC_CarryService_Runtime"
local CommandHandler = require "PNC/Carry/PNC_CarryService_Commands"
local FleeRescue = require "PNC/Carry/PNC_CarryService_FleeRescue"

CarryService.Policy = Policy
CarryService.Runtime = Runtime
CarryService.CommandHandler = CommandHandler
CarryService.FleeRescue = FleeRescue

CarryService.SelectCarryStyle = Policy.SelectCarryStyle
CarryService.ResolveBlueprintId = Policy.ResolveBlueprintId

CarryService.Commands = {
    StartPlayerCarry = Runtime.StartPlayerCarry,
    StartNPCCarry = Runtime.StartNPCCarry,
    RequestDrop = Runtime.RequestDrop,
    OnTargetRecovered = Runtime.OnTargetRecovered,
    OnCarrierInterrupted = Runtime.OnCarrierInterrupted,
    HandleRequest = CommandHandler.HandleRequest,
    Reset = Runtime.Reset,
}

CarryService.Queries = {
    GetByCarrier = Runtime.GetByCarrier,
    GetByTarget = Runtime.GetByTarget,
    GetBySession = Runtime.GetBySession,
    IsCarrying = function(carrierRef)
        return Runtime.GetByCarrier(carrierRef) ~= nil
    end,
    IsCarried = function(targetNpcId)
        return Runtime.GetByTarget(targetNpcId) ~= nil
    end,
    CanPlayerCarryTarget = Policy.CanPlayerCarryTarget,
    CanCompanionCarryTarget = Policy.CanCompanionCarryTarget,
    CanNPCCarryTarget = Policy.CanNPCCarryTarget,
    GetCompanionCarryMode = Policy.GetCompanionCarryMode,
    IsAlliedPair = Policy.IsAlliedPair,
}

CarryService.Pump = Runtime.Pump
CarryService.HandleRequest = CommandHandler.HandleRequest

local Authority = PNC.Choreography and PNC.Choreography.Authority or nil
if Authority and type(Authority.RegisterCloseListener) == "function" then
    Authority.RegisterCloseListener("carry_service", Runtime.OnSessionClosed)
end

local TickRegistry = PNC.Server and PNC.Server.TickRegistry
    or require "PNC/Server/Server/PNC_Server_TickRegistry"
if TickRegistry and type(TickRegistry.Register) == "function" then
    TickRegistry.Register("carry_service", {
        phase = "prepare",
        priority = 15,
        pump = Runtime.Pump,
    })
end

local cmdName = Const.CMD_CARRY_REQUEST or "CarryRequest"
if PNC.ServerCommandRouter and type(PNC.ServerCommandRouter.Register) == "function" then
    PNC.ServerCommandRouter.Register(cmdName, function(player, args)
        return CommandHandler.HandleRequest(player, args)
    end)
end

return CarryService
