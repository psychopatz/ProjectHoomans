-- Puppet Opera response transport and snapshots.
--
-- This provider owns server/client response delivery while the lifecycle
-- module owns session state, phase transitions, and actor release.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

PNC = PNC or {}
PNC.Choreography = PNC.Choreography or {}

local Opera = PNC.Choreography
local Authority = Opera.Authority or {}
Opera.Authority = Authority
local Internal = Authority.Internal or {}
Authority.Internal = Internal
local Const = PNC.Const or {}

local function sendToClient(player, command, payload)
    if not player then return false end
    local net = PNC.Network
    local sendFn = net and (net.SendToPlayer or (net.Internal and net.Internal.SendToPlayer))
    if type(sendFn) == "function" then
        return sendFn(player, command, payload) == true
    end
    local transport = PsychopatzCore and PsychopatzCore.Transport or nil
    if not transport then
        local ok, mod = pcall(require, "PsychopatzCore/Runtime/PC_Transport")
        if ok and type(mod) == "table" then transport = mod end
    end
    if transport and type(transport.SendToClient) == "function" then
        return transport.SendToClient(player, Const.MODULE, command, payload, {
            immediate = not transport.HasTickLoop(),
        }) == true
    end
    return false
end

local function sendState(session, includeTrace)
    if not session or not session.ownerPlayer then return false end
    return sendToClient(
        session.ownerPlayer,
        Const.CMD_CHOREOGRAPHY_STATE,
        Opera.BuildSnapshot(session, includeTrace == true)
    )
end

local function sendError(player, reason, existingSession)
    if not player then return false end
    if existingSession and not existingSession.closed then
        local snapshot = Opera.BuildSnapshot(existingSession, false)
        snapshot.lastError = tostring(reason or "choreography_request_rejected")
        return sendToClient(
            player,
            Const.CMD_CHOREOGRAPHY_STATE,
            snapshot
        )
    end
    return sendToClient(player, Const.CMD_CHOREOGRAPHY_STATE, {
        phase = Opera.Phases.ABORTED,
        lastError = tostring(reason or "choreography_request_rejected"),
        restored = true,
    })
end

Internal.sendToClient = sendToClient
Internal.sendState = sendState
Internal.sendError = sendError

return true

