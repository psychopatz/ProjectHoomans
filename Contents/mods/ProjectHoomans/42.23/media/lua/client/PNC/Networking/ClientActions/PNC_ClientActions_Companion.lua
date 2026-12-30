-- Companion command transport and local command orchestration.
PNC = PNC or {}
PNC.Client = PNC.Client or {}
PNC.Client.Internal = PNC.Client.Internal or {}

local Client = PNC.Client
local Const = PNC.Const
local Core = PNC.Core
local Internal = Client.Internal
local CommandIRBridge = PNC.ConvoEngine and PNC.ConvoEngine.CommandIRBridge
    or require "PNC/ConvoEngine/CommandIRBridge"

function Client.SendCompanionCommand(commandID, npcId, scope, context)
    local player = getSpecificPlayer and getSpecificPlayer(0) or nil
    local args
    local localReason
    local campSiteHint
    if not player or not PNC.CompanionCommands
        or not PNC.CompanionCommands.Get(commandID)
    then
        Internal.TraceCompanionCommand(commandID, npcId, scope, context, {
            status = "rejected",
            reason = "invalid_player_or_command",
        })
        return false, "invalid_player_or_command"
    end
    if tostring(commandID or "") == "camp" then
        local rejected
        rejected, localReason, campSiteHint = Internal.RejectUnsafeCampLocally(
            player, npcId, scope, context)
        if rejected then
            Internal.RecordCampClient("REJECTED", localReason
                or "camp_no_visible_site", commandID, npcId, scope, context)
            Internal.PublishLLMCommandResult(
                commandID,
                npcId,
                context,
                false,
                localReason or "camp_no_visible_site"
            )
            Internal.TraceCompanionCommand(commandID, npcId, scope, context, {
                status = "rejected",
                reason = localReason or "camp_no_visible_site",
            })
            return false, localReason or "camp_no_visible_site"
        end
    end
    args = {
        commandID = tostring(commandID),
        id = npcId and tostring(npcId) or nil,
        scope = scope and tostring(scope) or nil,
        radius = tonumber(Const.COMPANION_COMMAND_RADIUS) or 20,
        requestID = type(context) == "table" and context.requestID or nil,
        callID = type(context) == "table" and context.callID or nil,
        commandSource = type(context) == "table"
            and (context.commandSource or context.source or context.origin)
            or nil,
        dialogueID = type(context) == "table" and context.dialogueID or nil,
        campSiteHint = campSiteHint,
        targetIDs = Internal.GroupTargetIDs(scope, context),
        encounterEpisodeID = type(context) == "table"
            and context.encounterEpisodeID or nil,
    }
    if Core.IsClientOnly and Core.IsClientOnly() then
        local transport = (PsychopatzCore and PsychopatzCore.Transport)
            or require "PsychopatzCore/Runtime/PC_Transport"
        local cmd = Const.CMD_COMPANION_COMMAND or "CompanionCommand"
        if not transport or not transport.CanSendToAuthority(Const.MODULE, cmd) then
            Internal.RecordCampClient("REJECTED", "network_api_unavailable",
                commandID, npcId, scope, context)
            Internal.TraceCompanionCommand(commandID, npcId, scope, context, {
                status = "rejected",
                reason = "network_api_unavailable",
            })
            return false, "network_api_unavailable"
        end
        transport.SendToAuthority(
            Const.MODULE,
            cmd,
            args,
            player
        )
        Internal.RecordCampClient("PENDING", "network_queued", commandID, npcId,
            scope, context, campSiteHint)
        Internal.TraceCompanionCommand(commandID, npcId, scope, context, {
            status = "network_queued",
        })
        return true, "network_queued"
    end
    local affected, reason, affectedTargets, details =
        PNC.CompanionCommands.Execute(player, args)
    local succeeded = (tonumber(affected) or 0) > 0
    local src = tostring(args.commandSource or "")
    if CommandIRBridge and type(CommandIRBridge.EmitCommandFeedback) == "function"
        and src ~= "semantic_chat" and src ~= "llm_tool" and src ~= "companion_emote"
    then
        local feedbackTargets = (type(affectedTargets) == "table" and #affectedTargets > 0)
            and affectedTargets or npcId
        if feedbackTargets ~= nil then
            CommandIRBridge.EmitCommandFeedback(
                player,
                commandID,
                feedbackTargets,
                succeeded and "accepted" or "rejected",
                {
                    source = src ~= "" and src or "ui_command",
                    isGroup = tostring(scope or "") == "group",
                    target = type(context) == "table" and context.targetLabel or nil,
                }
            )
        end
    end
    Internal.RecordCampServer(commandID, npcId, scope, context, succeeded, reason,
        campSiteHint, details)
    Internal.PublishLLMCommandResult(
        commandID,
        npcId,
        context,
        succeeded,
        reason,
        affectedTargets
    )
    if not succeeded and Internal.IsCampRejectionReason(reason)
        and not Internal.IsCampEmoteContext(context)
    then
        Internal.ShowCampRejection(
            player,
            npcId,
            reason,
            context,
            Internal.CommandRecord(npcId, context)
        )
    end
    Internal.TraceCompanionCommand(commandID, npcId, scope, context, {
        status = succeeded and "applied" or "rejected",
        affected = tonumber(affected) or 0,
        reason = reason,
    })
    return succeeded, reason, affectedTargets, details
end
function Client.ExecuteCompanionCommand(commandID, npcId, scope, context)
    local definition = PNC.CompanionCommands
        and PNC.CompanionCommands.Get(commandID) or nil
    if not definition then return false end
    if definition.clientOnly == true then
        if commandID == "scavenge_nearby" then
            local policy = Client.GetScavengePolicy and Client.GetScavengePolicy() or {}
            local nextEnabled = policy.enabled == false
            local toggled = Client.SetScavengeEnabled
                and Client.SetScavengeEnabled(nextEnabled) == true or false
            Internal.TraceCompanionCommand(commandID, npcId, scope, context, {
                status = toggled and "toggled" or "rejected",
                reason = toggled and nil or "client_action_rejected",
            })
            return toggled
        end
        Internal.TraceCompanionCommand(commandID, npcId, scope, context, {
            status = "rejected",
            reason = "unsupported_client_action",
        })
        return false
    end
    return Client.SendCompanionCommand(commandID, npcId, scope, context)
end

return Client

