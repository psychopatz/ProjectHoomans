-- Stable server-authoritative debug-command entry point.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.ServerDebugCommandHandler =
    PNC.ServerDebugCommandHandler or {}
PNC.ServerDebugCommandHandler.Internal =
    PNC.ServerDebugCommandHandler.Internal or {}

require "PNC/Networking/Handlers/ServerDebugCommandHandler/PNC_ServerDebugCommandHandler_Core"
require "PNC/Networking/Handlers/ServerDebugCommandHandler/PNC_ServerDebugCommandHandler_Relationships"
require "PNC/Networking/Handlers/ServerDebugCommandHandler/PNC_ServerDebugCommandHandler_KnowledgeRecruitment"
require "PNC/Networking/Handlers/ServerDebugCommandHandler/PNC_ServerDebugCommandHandler_Diagnostics"
require "PNC/Networking/Handlers/ServerDebugCommandHandler/PNC_ServerDebugCommandHandler_ApiActions"
-- [folded from PNC_ServerDebugCommandHandler_BodyAudit.lua]
local Handler = PNC.ServerDebugCommandHandler
local Router = PNC.ServerCommandRouter
local Const = PNC.Const
local H = Handler.Internal

function H.HandleBodyAudit(player, args)
    if args.action == "audit_bodies" then
        local bodyLifecycle = PNC.BodyLifecycle
        if bodyLifecycle and bodyLifecycle.AuditLoadedBodies then
            bodyLifecycle.AuditLoadedBodies(PNC.Core.Now(), true)
        end
        PNC.Network.SendDebugRoster(
            player,
            bodyLifecycle and bodyLifecycle.BuildDebugRoster
                and bodyLifecycle.BuildDebugRoster() or {},
            true,
            bodyLifecycle and bodyLifecycle.LastAudit or {}
        )
        return true
    end
    return false
end
require "PNC/Networking/Handlers/ServerDebugCommandHandler/PNC_ServerDebugCommandHandler_Routing"

return PNC.ServerDebugCommandHandler
