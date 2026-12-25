--[[
    PNC Networking - Server Replication

    Stable entry point for transport fan-out, interest sets, roster deltas,
    record broadcasts, and detailed server payloads.
]]

PNC = PNC or {}
PNC.Network = PNC.Network or {}
PNC.Network.Internal = PNC.Network.Internal or {}

require "PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_Budget"
require "PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_Transport"
require "PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_Portraits"
require "PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_RosterInterest"
require "PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_Broadcasts"
require "PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_Character"
require "PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_DebugPayloads"
require "PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_Cognition"
require "PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_Colony"
do
    -- Compact, request-scoped results for PBrainZ gameplay tools.

    local Network = PNC.Network
    local Core = PNC.Core
    local Const = PNC.Const

    function Network.SendLLMSocialReactionResult(targetPlayer, result)
        local payload = type(result) == "table" and result or {}
        payload.serverTime = Core.Now()
        local fn = Network.SendToPlayer or (Network.Internal and Network.Internal.SendToPlayer)
        if type(fn) == "function" then
            return fn(targetPlayer, Const.CMD_LLM_SOCIAL_REACTION_RESULT, payload) == true
        end
        local transport = PsychopatzCore and PsychopatzCore.Transport or nil
        if not transport then
            local ok, mod = pcall(require, "PsychopatzCore/Runtime/PC_Transport")
            if ok and type(mod) == "table" then transport = mod end
        end
        if transport and type(transport.SendToClient) == "function" then
            local ok = transport.SendToClient(targetPlayer, Const.MODULE,
                Const.CMD_LLM_SOCIAL_REACTION_RESULT, payload, {
                    immediate = not transport.HasTickLoop(),
                })
            return ok == true
        end
        return false
    end
end
require "PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_Social"

return PNC.Network
