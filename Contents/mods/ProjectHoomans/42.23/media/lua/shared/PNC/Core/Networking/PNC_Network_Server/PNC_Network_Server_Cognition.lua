-- Transport adapter for the conversation-scoped NPC-cognition projection.
local Network = PNC.Network
local Core = PNC.Core
local Const = PNC.Const

function Network.SendSemanticCognition(
    targetPlayer,
    projection,
    reason,
    requestID,
    npcID,
    targetID
)
    local cognition = PNC and PNC.ConvoEngine
        and PNC.ConvoEngine.CognitionProjection or nil
    local memoryGossip = type(projection) == "table"
        and projection._memoryGossip or nil
    local worldKnowledgeGossip = type(projection) == "table"
        and projection._worldKnowledgeGossip or nil
    if type(projection) == "table" then
        projection._memoryGossip = nil
        projection._worldKnowledgeGossip = nil
    end
    if type(projection) == "table" and cognition
        and type(cognition.Compact) == "function"
    then
        projection = cognition.Compact(projection, npcID)
    end
    local payload = {
        projection = projection,
        reason = reason,
        requestID = requestID,
        npcID = npcID,
        targetID = targetID,
        serverTime = Core.Now(),
    }
    if type(memoryGossip) == "table"
        and type(memoryGossip.codes) == "table"
    then
        payload.g = memoryGossip.codes
        payload.gs = memoryGossip.subject
    end
    if type(worldKnowledgeGossip) == "table"
        and type(worldKnowledgeGossip.statements) == "table"
    then
        payload.wk = worldKnowledgeGossip
    end
    local fn = Network.SendToPlayer or (Network.Internal and Network.Internal.SendToPlayer)
    if type(fn) == "function" then
        return fn(targetPlayer, Const.CMD_SEMANTIC_COGNITION, payload) == true
    end
    local transport = PsychopatzCore and PsychopatzCore.Transport or nil
    if not transport then
        local ok, mod = pcall(require, "PsychopatzCore/Runtime/PC_Transport")
        if ok and type(mod) == "table" then transport = mod end
    end
    if transport and type(transport.SendToClient) == "function" then
        local ok = transport.SendToClient(targetPlayer, Const.MODULE,
            Const.CMD_SEMANTIC_COGNITION, payload, {
                immediate = not transport.HasTickLoop(),
            })
        return ok == true
    end
    return false
end

return Network
