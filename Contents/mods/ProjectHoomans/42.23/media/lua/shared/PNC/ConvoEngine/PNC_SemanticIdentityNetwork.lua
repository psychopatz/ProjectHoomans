-- Transport adapter for semantic identity validation results.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
PNC.Network = PNC.Network or {}
PNC.Const = PNC.Const or {}

local Network = PNC.Network
local Identity = PNC.ConvoEngine and PNC.ConvoEngine.IdentityExchange
local Internal = Network.Internal or {}

function Network.SendSemanticIdentityResult(targetPlayer, payload)
    payload = type(payload) == "table" and payload or {}
    if type(Internal.SendIdentityPayload) == "function" then
        return Internal.SendIdentityPayload(
            targetPlayer,
            PNC.Const.CMD_SEMANTIC_IDENTITY_RESULT,
            payload
        )
    end
    payload.serverTime = PNC.Core and PNC.Core.Now and PNC.Core.Now() or 0
    local command = PNC.Const.CMD_SEMANTIC_IDENTITY_RESULT
    local sendFn = Network.SendToPlayer or Internal.SendToPlayer
    if type(sendFn) == "function" then
        return sendFn(targetPlayer, command, payload) == true
    end
    local transport = PsychopatzCore and PsychopatzCore.Transport or nil
    if not transport then
        local ok, mod = pcall(require, "PsychopatzCore/Runtime/PC_Transport")
        if ok and type(mod) == "table" then transport = mod end
    end
    if transport and type(transport.SendToClient) == "function" then
        return transport.SendToClient(targetPlayer, PNC.Const.MODULE, command, payload, {
            immediate = not transport.HasTickLoop(),
        }) == true
    end
    return false
end

return Identity or Network
