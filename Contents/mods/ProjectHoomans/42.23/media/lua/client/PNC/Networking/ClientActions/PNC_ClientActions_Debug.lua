-- Debug action transport for the client action façade.
--
-- The façade owns authorization and transport. Action-specific local
-- behavior lives in focused handler modules so new debug hooks do not grow
-- this networking entry point into another dispatcher monolith.
local PC_RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
PNC = PNC or {}
PNC.Client = PNC.Client or {}

local Client = PNC.Client
local Const = PNC.Const
local Core = PNC.Core

local CONTINUE = "__pnc_debug_dispatch_continue"
local handlers = {}
local handlerModules = {
    require "PNC/Networking/ClientActions/PNC_ClientActions_Debug_Companion",
    require "PNC/Networking/ClientActions/PNC_ClientActions_Debug_Relationship",
    require "PNC/Networking/ClientActions/PNC_ClientActions_Debug_State",
    require "PNC/Networking/ClientActions/PNC_ClientActions_Debug_Spawn",
}

for index = 1, #handlerModules do
    local module = handlerModules[index]
    for action, handler in pairs(module) do
        handlers[action] = handler
    end
end

local function dispatchLocal(action, player, args)
    local handler = handlers[action]
    if handler then
        local result, reason, details = handler(player, args)
        if reason ~= CONTINUE then
            return result, reason, details
        end
    end
    if PNC.API and args.id then
        return PNC.API.DebugCommand(args.id, action, args)
    end
    return false
end

function Client.SendDebug(action, payload)
    local player = getSpecificPlayer(0)
    local args = payload or {}
    args.action = action
    if action == "set_map_known" and player then
        args.playerKey = player.getUsername and player:getUsername()
            or player.getOnlineID and tostring(player:getOnlineID())
            or nil
    end
    if not Client.CanUseDebug() then
        return false
    end
    -- Multiplayer debug mutations must always cross the authoritative
    -- client-command boundary. Hosted/listen configurations may expose both
    -- client and server capabilities to Lua; relying on IsClientOnly there can
    -- execute a local-only spawn and leave the dedicated/server world unaware.
    if PC_RuntimeRole.IsClient() and player then
        local transport = (PsychopatzCore and PsychopatzCore.Transport)
            or require "PsychopatzCore/Runtime/PC_Transport"
        if not transport or not transport.CanSendToAuthority(Const.MODULE, Const.CMD_DEBUG) then
            return false
        end
        transport.SendToAuthority(Const.MODULE, Const.CMD_DEBUG, args, player)
        return true
    end
    return dispatchLocal(action, player, args)
end

return Client
