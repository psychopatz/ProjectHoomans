PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
-- Authority diagnostic adapters. Domain services retain snapshot and action policy.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local Router = PNC.ServerCommandRouter
local Const = PNC.Const
local Network = PNC.Network

Router.Register(Const.CMD_FACTION_DEBUG_REQUEST,
    function(player, args, rawArgs)
        if not Router.CanUseDebug(player) then
            Network.SendFactionDebug(player, nil, false, "not_authorized")
            return
        end
        Network.SendFactionDebug(
            player,
            PNC.FactionDebug.BuildSnapshot(
                rawArgs and rawArgs.factionID,
                rawArgs and rawArgs.npcID,
                nil,
                player,
                rawArgs and rawArgs.targetFactionID
            ),
            true,
            nil
        )
    end
)

Router.Register(Const.CMD_FACTION_MEMBERS_REQUEST, function(player)
    local snapshot
    local reason
    snapshot, reason = PNC.FactionMembership.BuildSnapshot(player)
    Network.SendFactionMembers(player, snapshot, reason)
end)

Router.Register(Const.CMD_FACTION_MEMBER_ACTION, function(player, args)
    local snapshot
    local reason
    snapshot, reason = PNC.FactionMembership.PerformAction(player, args)
    Network.SendFactionMembers(player, snapshot, reason)
end)

Router.Register(Const.CMD_COMMUNITY_DEBUG_REQUEST,
    function(player, args, rawArgs)
        if not Router.CanUseDebug(player) then
            Network.SendCommunityDebug(player, nil, false, "not_authorized")
            return
        end
        Network.SendCommunityDebug(
            player,
            PNC.CommunityDebug.BuildSnapshot(
                rawArgs and rawArgs.communityID,
                rawArgs and rawArgs.factionID,
                rawArgs and rawArgs.npcID,
                nil,
                player
            ),
            true,
            nil
        )
    end
)

Router.Register(Const.CMD_NEEDS_DEBUG_REQUEST,
    function(player, args, rawArgs)
        if not Router.CanUseDebug(player) then
            Network.SendNeedsDebug(player, nil, false, "not_authorized")
            return
        end
        Network.SendNeedsDebug(
            player,
            PNC.NeedsDebug.BuildSnapshot(
                rawArgs and rawArgs.groupID,
                rawArgs and rawArgs.npcID,
                nil
            ),
            true,
            nil
        )
    end
)

Router.Register(Const.CMD_DIRECTOR_DEBUG_REQUEST,
    function(player, args, rawArgs)
        if not Router.CanUseDebug(player) then
            Network.SendDirectorDebug(player, nil, false, "not_authorized")
            return
        end
        Network.SendDirectorDebug(
            player,
            PNC.AbstractDirectorDebug.BuildSnapshot(
                rawArgs and rawArgs.groupID,
                rawArgs and rawArgs.locationID,
                nil,
                rawArgs and rawArgs.populationSectorID
            ),
            true,
            nil
        )
    end
)

Router.Register(Const.CMD_SEMANTIC_SOCIAL_DEBUG_REQUEST,
    function(player)
        if not Router.CanUseDebug(player) then
            Network.SendSemanticSocialDebug(
                player, nil, false, "not_authorized"
            )
            return
        end
        local sessionSvc = PNC.ConvoEngine and PNC.ConvoEngine.ConvoSessionService or nil
        if not sessionSvc or type(sessionSvc.Snapshot) ~= "function" then
            Network.SendSemanticSocialDebug(
                player, nil, true, "semantic_social_debug_unavailable"
            )
            return
        end
        Network.SendSemanticSocialDebug(
            player, sessionSvc.Snapshot(), true, nil
        )
    end
)

Router.Register(Const.CMD_UNIFIED_AI_DEBUG_REQUEST,
    function(player, args, rawArgs)
        if not Router.CanUseDebug(player) then
            Network.SendUnifiedAIDebug(
                player, nil, false, "not_authorized"
            )
            return
        end
        local service = PNC.UnifiedAIDebugService
        if not service or type(service.BuildSnapshot) ~= "function" then
            Network.SendUnifiedAIDebug(
                player, nil, true, "unified_ai_debug_unavailable"
            )
            return
        end
        local npcId = rawArgs and rawArgs.npcId or (args and args.npcId) or nil
        Network.SendUnifiedAIDebug(
            player, service.BuildSnapshot(npcId, player), true, nil
        )
    end
)

Router.Register(Const.CMD_WORLD_EFFECT_DEBUG_REQUEST,
    function(player, args, rawArgs)
        if not Router.CanUseDebug(player) then
            Network.SendWorldEffectDebug(player, nil, false,
                "not_authorized")
            return
        end
        local service = PNC.WorldEffectService
        if not service or not service.BuildSnapshot then
            Network.SendWorldEffectDebug(player, nil, true,
                "world_effect_service_unavailable")
            return
        end
        local reconcileResult
        if rawArgs and rawArgs.action == "force_reconcile_loaded"
            and type(service.ForceReconcileLoaded) == "function"
        then
            reconcileResult = service.ForceReconcileLoaded(nil, rawArgs.limit)
        end
        local snapshot = service.BuildSnapshot({
            state = rawArgs and rawArgs.state,
            kind = rawArgs and rawArgs.kind,
            limit = rawArgs and rawArgs.limit,
            includeHusks = true,
        })
        if reconcileResult then
            snapshot.reconcileResult = reconcileResult
        end
        Network.SendWorldEffectDebug(player, snapshot, true, nil)
    end
)
