local Network = PNC.Network
local Internal = Network.Internal
local Core = PNC.Core
local Const = PNC.Const

local function sendGuardedAdapter(targetPlayer, moduleId, command, payload)
    if targetPlayer and type(Internal.SendGuarded) == "function" then
        return Internal.SendGuarded(targetPlayer, moduleId, command, payload)
    end
    if type(sendServerCommand) == "function" then
        if targetPlayer ~= nil then
            sendServerCommand(targetPlayer, moduleId, command, payload)
        else
            sendServerCommand(moduleId, command, payload)
        end
        return true
    end
    return false
end

local function sendPayload(targetPlayer, command, payload, opts)
    local fn = Internal.SendToPlayer or Network.SendToPlayer
    if type(fn) == "function" then
        return fn(targetPlayer, command, payload, opts) == true
    end
    local transport = PsychopatzCore and PsychopatzCore.Transport or nil
    if not transport then
        local ok, mod = pcall(require, "PsychopatzCore/Runtime/PC_Transport")
        if ok and type(mod) == "table" then transport = mod end
    end
    if transport and type(transport.SendToClient) == "function" then
        local ok = transport.SendToClient(targetPlayer, Const.MODULE, command, payload, {
            customSender = type(opts) == "table" and opts.customSender or nil,
            immediate = not transport.HasTickLoop(),
        })
        return ok == true
    end
    return false
end

function Network.SendColonyManagement(targetPlayer, snapshot, scope, options)
    options = type(options) == "table" and options or {}
    local payload = { snapshot = snapshot, serverTime = Core.Now() }
    if scope ~= nil then payload.scope = tostring(scope) end
    if options.sectioned == true then
        payload.sectioned = true
        payload.sections = options.sections
    end
    -- The colony-management projection is the largest mod payload, so remote
    -- delivery routes through Internal.SendChunked via Network.SendToPlayer.
    return sendPayload(targetPlayer, Const.CMD_COLONY_MANAGEMENT, payload)
end

function Network.SendColonyJournal(targetPlayer, delta)
    local payload = { delta = delta, serverTime = Core.Now() }
    return sendPayload(targetPlayer, Const.CMD_COLONY_JOURNAL, payload, {
        customSender = sendGuardedAdapter,
    })
end

function Network.SendSettlementDelta(targetPlayer, settlement, actionResult, storage)
    local payload = {
        settlement = settlement,
        actionResult = actionResult,
        storage = storage,
        serverTime = Core.Now(),
    }
    return sendPayload(targetPlayer, Const.CMD_SETTLEMENT_DELTA, payload)
end

function Network.SendColonyKnowledgeDelta(targetPlayer, delta)
    return sendPayload(targetPlayer, Const.CMD_COLONY_KNOWLEDGE_DELTA, {
        delta = delta,
        serverTime = Core.Now(),
    })
end

function Network.SendWorldDiscovery(targetPlayer, payload)
    Internal.SendIdentityPayload(
        targetPlayer,
        Const.CMD_WORLD_DISCOVERY_STATE,
        payload
    )
end
