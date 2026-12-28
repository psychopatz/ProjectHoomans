-- Client-side group fanout member dispatch boundary.

PNC = PNC or {}
PNC.Conversation = PNC.Conversation or {}
local Group = PNC.Conversation.Group
local Internal = Group.Internal or {}
local Dispatch = {}

local cloneIR = Internal.CloneIR
local runtimeNow = Internal.RuntimeNow
local audit = Internal.Audit

if not cloneIR or not runtimeNow or not audit then
    Internal.FanoutMemberDispatch = Dispatch
    return Dispatch
end

function Dispatch.Process(group, value, primaryResult, member, dispatchOpts)
    dispatchOpts = type(dispatchOpts) == "table" and dispatchOpts or {}
    local input = group.dialogueInput
    local internal = input and input.Internal or nil
    local host = member.host
    local requestID = group:RequestID(member.id)
    local queued = 0
    host.semanticRequestID = requestID
    local ok, reason = pcall(function()
        local router = internal.RouterFor(host)
        if not router or type(router.ProcessIR) ~= "function" then
            error("group_member_router_unavailable")
        end
        -- Reuse the single shared player/world context snapshot built once per submit
        -- instead of re-querying Java world/player state for every group member.
        local context = {}
        local shared = group._sharedTurnSnapshot
        if type(shared) == "table" then
            for k, v in pairs(shared) do context[k] = v end
        else
            context = internal.ShallowContext(host)
        end
        if dispatchOpts.interjection and type(dispatchOpts.interjection.context) == "table" then
            for k, v in pairs(dispatchOpts.interjection.context) do
                context[k] = v
            end
        end
        local ConvoEngine = PsychopatzCore and PsychopatzCore.ConvoEngine or nil
        if ConvoEngine and type(ConvoEngine.BindTurnTokens) == "function" then
            local observer = { id = member.id, name = member.name, relationships = context.relationships }
            context.tokens = ConvoEngine.BindTurnTokens(
                observer,
                observer,
                group.player and { id = "player", isPlayer = true, name = "you" } or nil,
                primaryResult.target or nil,
                context.tokens
            )
        end
        local options = {
            timestamp = internal.Now and internal.Now() or runtimeNow(),
            groupID = group.id,
            groupTurnID = group.activeTurn and group.activeTurn.id,
            groupMemberID = member.id,
        }
        local result = router:ProcessIR(
            cloneIR(primaryResult.ir), context, options)
        host.lastSemanticDialogueResult = result
        if result.accepted == true then
            if internal.RecordContextTurn then
                internal.RecordContextTurn(host, result.ir, {
                    timestamp = options.timestamp,
                    speaker = "player",
                    source = "group_player_input",
                })
            end
            local actionResult
            if internal.DispatchAction then
                actionResult = internal.DispatchAction(host, result, value)
            end
            if dispatchOpts.suppressDialogue ~= true and internal.QueueDeterministicResponse then
                local responseQueued =
                    internal.QueueDeterministicResponse(
                    host, value, result, actionResult, {
                        groupConversation = group,
                        session = group:PrimarySession(),
                        speakerID = member.id,
                        speakerName = member.name,
                        participants = group.participantIDs,
                        groupID = group.id,
                        groupTurnID = group.activeTurn
                            and group.activeTurn.id,
                        interjection = dispatchOpts.interjection,
                    }
                )
                if responseQueued == true then queued = queued + 1 end
            end
        end
        audit(group, "semantic.group.member", {
            groupID = group.id,
            turnID = group.activeTurn and group.activeTurn.id,
            npcID = member.id,
            requestID = requestID,
            accepted = result.accepted == true,
            route = result.decision and result.decision.route,
            branch = result.decision and result.decision.branch,
            action = result.ir and result.ir.action,
        }, { requestID = requestID })
    end)
    host.semanticRequestID = nil
    if not ok then
        audit(group, "semantic.group.member_failed", {
            groupID = group.id,
            turnID = group.activeTurn and group.activeTurn.id,
            npcID = member.id,
            requestID = requestID,
            reason = tostring(reason),
        }, { requestID = requestID })
    end
    return queued
end

Internal.FanoutMemberDispatch = Dispatch

return Dispatch
