-- Gameplay request adapters. Domain services retain policy and mutation.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local Router = PNC.ServerCommandRouter
local Const = PNC.Const
local CompanionCommands = PNC.CompanionCommands
local MapCommandService = PNC.MapCommandService
local CommandIRBridge = PNC.ConvoEngine and PNC.ConvoEngine.CommandIRBridge
    or require "PNC/ConvoEngine/CommandIRBridge"

local function isColonistActivityCommand(args)
    return tostring(args and args.commandSource or "")
            == "colonist_activities"
        or string.match(tostring(args and args.commandID or ""), "^manual_")
            ~= nil
end

local function sendToPlayer(player, command, payload)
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

Router.Register(Const.CMD_COMPANION_COMMAND, function(player, args)
    if not args.commandID then return end
    if CompanionCommands and CompanionCommands.Execute then
        local affected, reason, affectedTargets, details =
            CompanionCommands.Execute(player, args)
        local src = tostring(args.commandSource or "")
        if CommandIRBridge and type(CommandIRBridge.EmitCommandFeedback) == "function"
            and src ~= "semantic_chat" and src ~= "llm_tool" and src ~= "companion_emote"
        then
            local feedbackTargets = (type(affectedTargets) == "table" and #affectedTargets > 0)
                and affectedTargets or args.id
            if feedbackTargets ~= nil then
                CommandIRBridge.EmitCommandFeedback(
                    player,
                    args.commandID,
                    feedbackTargets,
                    (tonumber(affected) or 0) > 0 and "accepted" or "rejected",
                    {
                        source = src ~= "" and src or "network_command",
                        isGroup = tostring(args.scope or "") == "group",
                    }
                )
            end
        end
        if tostring(args.commandID) == "camp"
            or tostring(args.commandSource or "") == "companion_emote"
            or tostring(args.commandSource or "") == "llm_tool"
            or isColonistActivityCommand(args)
        then
            sendToPlayer(
                player,
                Const.CMD_COMPANION_COMMAND_RESULT,
                {
                    commandID = tostring(args.commandID),
                    id = args.id,
                    dialogueID = args.dialogueID,
                    scope = args.scope,
                    affected = tonumber(affected) or 0,
                    accepted = (tonumber(affected) or 0) > 0,
                    reason = tostring(reason),
                    targets = affectedTargets,
                    details = details,
                    requestID = args.requestID,
                    callID = args.callID,
                    commandSource = args.commandSource,
                }
            )
        end
        if isColonistActivityCommand(args)
            and PNC.Core and PNC.Core.Log
        then
            PNC.Core.Log(tonumber(affected) and affected > 0
                    and "INFO" or "WARN",
                "manual_activity_command npc="
                    .. tostring(args.id or "group")
                    .. " command=" .. tostring(args.commandID or "")
                    .. " affected=" .. tostring(affected or 0)
                    .. " reason=" .. tostring(reason or "unknown")
                    .. " requestID=" .. tostring(args.requestID or "")
                    .. " source=" .. tostring(args.commandSource or "network"))
        end
        if tostring(args.commandID) == "manual_corpse_haul"
            and PNC.Core and PNC.Core.Log
        then
            PNC.Core.Log(tonumber(affected) and affected > 0
                    and "INFO" or "WARN",
                "manual_corpse_haul_command npc="
                    .. tostring(args.id or "group")
                    .. " affected=" .. tostring(affected or 0)
                    .. " reason=" .. tostring(reason or "unknown")
                    .. " requestID=" .. tostring(args.requestID or "")
                    .. " source=" .. tostring(args.commandSource or "network"))
        end
    end
end)

Router.Register(Const.CMD_MAP_COMMAND, function(player, args)
    local result = MapCommandService and MapCommandService.Execute
        and MapCommandService.Execute(player, args, {
            debugAuthorized = Router.CanUseDebug(player),
            source = "network",
        }) or {
            ok = false,
            reason = "map_commands_unavailable",
        }
    sendToPlayer(player, Const.CMD_MAP_COMMAND_RESULT, result)
end)

Router.Register(Const.CMD_FACTION_TOLL_RESPONSE, function(player, args)
    args = type(args) == "table" and args or {}
    if args.kind == "surrender_mercy"
        or string.sub(tostring(args.demandID or ""), 1, 10) == "surrender:"
    then
        local ceasefire = PNC.CeasefireService
        local npcID = tostring(args.surrendererID or string.sub(tostring(args.demandID or ""), 11))
        local npcRecord = npcID ~= "" and PNC.Registry and PNC.Registry.Get and PNC.Registry.Get(npcID) or nil
        if ceasefire and type(ceasefire.ResolveMercyDecision) == "function" and npcRecord then
            local uname = player and player.getUsername and tostring(player:getUsername() or "") or "player"
            local playerRef = {
                isPlayer = true,
                key = "player:" .. uname,
                id = uname,
                x = player and player.getX and tonumber(player:getX()) or 0,
                y = player and player.getY and tonumber(player:getY()) or 0,
                actor = player,
            }
            local ok, reason = ceasefire.ResolveMercyDecision(npcRecord, playerRef, args.response)
            sendToPlayer(player, Const.CMD_FACTION_TOLL, {
                kind = "result",
                ok = ok == true,
                reason = reason,
                demandID = args.demandID,
            })
        end
        return
    end
    local tolls = PNC.FactionTolls
    if tolls and tolls.HandleResponse then
        tolls.HandleResponse(player, args)
    end
end)

Router.Register(Const.CMD_SCAVENGE_REQUEST, function(player, args)
    args = type(args) == "table" and args or {}
    local runtime = PNC.ScavengeRuntime
    if not runtime or type(runtime.HandleRequest) ~= "function" then
        return
    end
    local ok, reason, snapshot = runtime.HandleRequest(player, args)
    if ok and snapshot then
        sendToPlayer(player, Const.CMD_SCAVENGE_STATE, snapshot)
    elseif not ok then
        sendToPlayer(player, Const.CMD_SCAVENGE_STATE, {
            policyOnly = true,
            requestFailed = true,
            requestAction = tostring(args.action or ""),
            reason = tostring(reason or "scavenge_request_failed"),
            npcId = args.npcId,
        })
    end
end)
