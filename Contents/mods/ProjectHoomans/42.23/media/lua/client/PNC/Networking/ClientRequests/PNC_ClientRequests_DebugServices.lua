-- Knowledge, needs, director, and world-effect debug request transport.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
PNC.Client = PNC.Client or {}
PNC.Client.Internal = PNC.Client.Internal or {}

local Client = PNC.Client
local Internal = Client.Internal
local Const = PNC.Const
local Core = PNC.Core
local ClientState = PNC.Network.ClientState

function Client.RequestKnowledgeDebug(npcID, showTruth, descriptorID, profileRequestID)
    if not Client.CanUseDebug() then return false, "not_authorized" end
    npcID = tostring(npcID or "")
    local player = Internal.GetPlayer()
    local args = {
        npcID = npcID,
        showTruth = showTruth ~= false,
        descriptorID = descriptorID,
        profileRequestID = profileRequestID,
    }
    ClientState.lastKnowledgeDebugRequestAt = Core.Now()
    if Core.IsClientOnly and Core.IsClientOnly() then
        local transport = (PsychopatzCore and PsychopatzCore.Transport)
            or require "PsychopatzCore/Runtime/PC_Transport"
        if player and transport and transport.CanSendToAuthority(Const.MODULE, Const.CMD_KNOWLEDGE_DEBUG_REQUEST) then
            transport.SendToAuthority(Const.MODULE,
                Const.CMD_KNOWLEDGE_DEBUG_REQUEST, args, player)
            return true
        end
        return false, "player_unavailable"
    end
    if not PNC.NPCKnowledge
        or not PNC.NPCKnowledge.BuildDebugSnapshotForPlayer
    then
        return false, "knowledge_service_unavailable"
    end
    local snapshot, reason = PNC.NPCKnowledge.BuildDebugSnapshotForPlayer(
        player, npcID, args.showTruth, descriptorID)
    if profileRequestID then
        if PNC.CharacterWindow and PNC.CharacterWindow.ReceiveDebugProfile then
            PNC.CharacterWindow.ReceiveDebugProfile(profileRequestID, snapshot)
        end
        return snapshot ~= nil, reason
    end
    ClientState.knowledgeDebugAuthorized = true
    ClientState.knowledgeDebug, ClientState.knowledgeDebugReason =
        snapshot, reason
    if PNC.KnowledgeDebugUI and PNC.KnowledgeDebugUI.ReceiveSnapshot then
        PNC.KnowledgeDebugUI.ReceiveSnapshot(snapshot)
    end
    return snapshot ~= nil, reason
end

function Client.RequestWorldKnowledgeDebug(actorID, factID, options)
    if not Client.CanUseDebug() then
        ClientState.worldKnowledgeDebugAuthorized = false
        ClientState.worldKnowledgeDebug = nil
        ClientState.worldKnowledgeDebugReason = "not_authorized"
        return false, "not_authorized"
    end
    options = type(options) == "table" and options or {}
    local player = Internal.GetPlayer()
    local args = {
        actorID = actorID and tostring(actorID) or nil,
        factID = factID and tostring(factID) or nil,
        kind = options.kind,
        producer = options.producer,
        retention = options.retention,
        subjectID = options.subjectID,
        locationID = options.locationID,
        language = options.language,
        factLimit = options.factLimit,
        actorLimit = options.actorLimit,
        referenceLimit = options.referenceLimit,
        candidateLimit = options.candidateLimit,
        traceLimit = options.traceLimit,
    }
    ClientState.lastWorldKnowledgeDebugRequestAt = Core.Now()
    if Core.IsClientOnly and Core.IsClientOnly() then
        local transport = (PsychopatzCore and PsychopatzCore.Transport)
            or require "PsychopatzCore/Runtime/PC_Transport"
        if player and transport and transport.CanSendToAuthority(Const.MODULE, Const.CMD_WORLD_KNOWLEDGE_DEBUG_REQUEST) then
            transport.SendToAuthority(Const.MODULE,
                Const.CMD_WORLD_KNOWLEDGE_DEBUG_REQUEST, args, player)
            return true, "sent"
        end
        return false, "player_unavailable"
    end
    local service = PNC.WorldKnowledgeDebug
    if not service or not service.BuildSnapshotForPlayer then
        return false, "world_knowledge_debug_unavailable"
    end
    local snapshot, reason = service.BuildSnapshotForPlayer(player, args)
    ClientState.worldKnowledgeDebugAuthorized = snapshot ~= nil
    ClientState.worldKnowledgeDebug = snapshot
    ClientState.worldKnowledgeDebugReason = reason
    ClientState.lastWorldKnowledgeDebugReceiveAt = Core.Now()
    if PNC.WorldKnowledgeDebugUI
        and PNC.WorldKnowledgeDebugUI.ReceiveSnapshot
    then
        PNC.WorldKnowledgeDebugUI.ReceiveSnapshot(snapshot)
    end
    return snapshot ~= nil, reason
end

function Client.RequestNeedsDebug(groupID, npcID)
    local player = Internal.GetPlayer()
    if not Client.CanUseDebug() then
        ClientState.needsDebugAuthorized, ClientState.needsDebug = false, nil
        ClientState.needsDebugReason = "not_authorized"
        return false
    end
    ClientState.lastNeedsDebugRequestAt = Core.Now()
    if Core.IsClientOnly and Core.IsClientOnly() then
        local transport = (PsychopatzCore and PsychopatzCore.Transport)
            or require "PsychopatzCore/Runtime/PC_Transport"
        if player and transport and transport.CanSendToAuthority(Const.MODULE, Const.CMD_NEEDS_DEBUG_REQUEST) then
            transport.SendToAuthority(Const.MODULE,
                Const.CMD_NEEDS_DEBUG_REQUEST,
                { groupID = groupID, npcID = npcID }, player)
            return true
        end
        return false
    end
    if not PNC.NeedsDebug or not PNC.NeedsDebug.BuildSnapshot then
        return false
    end
    ClientState.needsDebugAuthorized = true
    ClientState.needsDebug = PNC.NeedsDebug.BuildSnapshot(
        groupID, npcID, nil)
    ClientState.needsDebugReason = nil
    ClientState.lastNeedsDebugReceiveAt = Core.Now()
    return true
end

function Client.RequestDirectorDebug(groupID, locationID, populationSectorID)
    local player = Internal.GetPlayer()
    local args = {
        groupID = groupID,
        locationID = locationID,
        populationSectorID = populationSectorID,
    }
    if not Client.CanUseDebug() then
        ClientState.directorDebugAuthorized = false
        ClientState.directorDebug = nil
        ClientState.directorDebugReason = "not_authorized"
        return false
    end
    ClientState.lastDirectorDebugRequestAt = Core.Now()
    if Core.IsClientOnly and Core.IsClientOnly() then
        local transport = (PsychopatzCore and PsychopatzCore.Transport)
            or require "PsychopatzCore/Runtime/PC_Transport"
        if player and transport and transport.CanSendToAuthority(Const.MODULE, Const.CMD_DIRECTOR_DEBUG_REQUEST) then
            transport.SendToAuthority(Const.MODULE,
                Const.CMD_DIRECTOR_DEBUG_REQUEST, args, player)
            return true
        end
        return false
    end
    if not PNC.AbstractDirectorDebug then return false end
    ClientState.directorDebugAuthorized = true
    ClientState.directorDebug = PNC.AbstractDirectorDebug.BuildSnapshot(
        groupID, locationID, nil, populationSectorID)
    ClientState.directorDebugReason = nil
    ClientState.lastDirectorDebugReceiveAt = Core.Now()
    return true
end

function Client.RequestSemanticSocialDebug()
    local player = Internal.GetPlayer()
    if not Client.CanUseDebug() then
        ClientState.semanticSocialDebugAuthorized = false
        ClientState.semanticSocialDebug = nil
        ClientState.semanticSocialDebugReason = "not_authorized"
        return false, "not_authorized"
    end
    ClientState.lastSemanticSocialDebugRequestAt = Core.Now()
    if Core.IsClientOnly and Core.IsClientOnly() then
        local transport = (PsychopatzCore and PsychopatzCore.Transport)
            or require "PsychopatzCore/Runtime/PC_Transport"
        if player and transport and transport.CanSendToAuthority(Const.MODULE, Const.CMD_SEMANTIC_SOCIAL_DEBUG_REQUEST) then
            transport.SendToAuthority(Const.MODULE,
                Const.CMD_SEMANTIC_SOCIAL_DEBUG_REQUEST, {}, player)
            return true, "sent"
        end
        return false, "player_unavailable"
    end
    local sessionSvc = PNC.ConvoEngine and PNC.ConvoEngine.ConvoSessionService or nil
    if not sessionSvc or type(sessionSvc.Snapshot) ~= "function" then
        return false, "semantic_social_debug_unavailable"
    end
    ClientState.semanticSocialDebugAuthorized = true
    ClientState.semanticSocialDebug = sessionSvc.Snapshot()
    ClientState.semanticSocialDebugReason = nil
    ClientState.lastSemanticSocialDebugReceiveAt = Core.Now()
    return true
end

function Client.RequestWorldEffectDebug(state, kind, limit)
    local player = Internal.GetPlayer()
    local args = {
        state = state, kind = kind, limit = limit, includeHusks = true,
    }
    if not Client.CanUseDebug() then
        ClientState.worldEffectDebugAuthorized = false
        ClientState.worldEffectDebug = nil
        ClientState.worldEffectDebugReason = "not_authorized"
        return false
    end
    ClientState.lastWorldEffectDebugRequestAt = Core.Now()
    if Core.IsClientOnly and Core.IsClientOnly() then
        local transport = (PsychopatzCore and PsychopatzCore.Transport)
            or require "PsychopatzCore/Runtime/PC_Transport"
        if player and transport and transport.CanSendToAuthority(Const.MODULE, Const.CMD_WORLD_EFFECT_DEBUG_REQUEST) then
            transport.SendToAuthority(Const.MODULE,
                Const.CMD_WORLD_EFFECT_DEBUG_REQUEST, args, player)
            return true
        end
        return false
    end
    if not PNC.WorldEffectService
        or not PNC.WorldEffectService.BuildSnapshot
    then
        return false
    end
    ClientState.worldEffectDebugAuthorized = true
    local reconcileResult
    if args.action == "force_reconcile_loaded"
        and type(PNC.WorldEffectService.ForceReconcileLoaded) == "function"
    then
        reconcileResult = PNC.WorldEffectService.ForceReconcileLoaded(nil, args.limit)
    end
    local snapshot = PNC.WorldEffectService.BuildSnapshot(args)
    if reconcileResult and type(snapshot) == "table" then
        snapshot.reconcileResult = reconcileResult
    end
    ClientState.worldEffectDebug = snapshot
    ClientState.worldEffectDebugReason = nil
    ClientState.lastWorldEffectDebugReceiveAt = Core.Now()
    return true
end

function Client.ForceReconcileLoadedWorldEffects(state, kind, limit)
    local player = Internal.GetPlayer()
    local args = {
        action = "force_reconcile_loaded",
        state = state or "PENDING",
        kind = kind,
        limit = tonumber(limit) or 100,
        includeHusks = true,
    }
    if not Client.CanUseDebug() then
        ClientState.worldEffectDebugAuthorized = false
        ClientState.worldEffectDebug = nil
        ClientState.worldEffectDebugReason = "not_authorized"
        return false
    end
    ClientState.lastWorldEffectDebugRequestAt = Core.Now()
    if Core.IsClientOnly and Core.IsClientOnly() then
        local transport = (PsychopatzCore and PsychopatzCore.Transport)
            or require "PsychopatzCore/Runtime/PC_Transport"
        if player and transport and transport.CanSendToAuthority(Const.MODULE, Const.CMD_WORLD_EFFECT_DEBUG_REQUEST) then
            transport.SendToAuthority(Const.MODULE,
                Const.CMD_WORLD_EFFECT_DEBUG_REQUEST, args, player)
            return true
        end
        return false
    end
    if not PNC.WorldEffectService
        or not PNC.WorldEffectService.BuildSnapshot
    then
        return false
    end
    local reconcileResult
    if type(PNC.WorldEffectService.ForceReconcileLoaded) == "function" then
        reconcileResult = PNC.WorldEffectService.ForceReconcileLoaded(nil, args.limit)
    end
    local snapshot = PNC.WorldEffectService.BuildSnapshot(args)
    if reconcileResult and type(snapshot) == "table" then
        snapshot.reconcileResult = reconcileResult
    end
    ClientState.worldEffectDebugAuthorized = true
    ClientState.worldEffectDebug = snapshot
    ClientState.worldEffectDebugReason = nil
    ClientState.lastWorldEffectDebugReceiveAt = Core.Now()
    return true
end

function Client.RequestUnifiedAIDebug(npcId)
    local player = Internal.GetPlayer()
    if not Client.CanUseDebug() then
        ClientState.unifiedAIDebugAuthorized = false
        ClientState.unifiedAIDebug = nil
        ClientState.unifiedAIDebugReason = "not_authorized"
        return false, "not_authorized"
    end
    ClientState.lastUnifiedAIDebugRequestAt = Core.Now()
    local args = { npcId = npcId }
    if Core.IsClientOnly and Core.IsClientOnly() then
        local transport = (PsychopatzCore and PsychopatzCore.Transport)
            or require "PsychopatzCore/Runtime/PC_Transport"
        if player and transport and transport.CanSendToAuthority(Const.MODULE, Const.CMD_UNIFIED_AI_DEBUG_REQUEST) then
            transport.SendToAuthority(Const.MODULE,
                Const.CMD_UNIFIED_AI_DEBUG_REQUEST, args, player)
            return true, "sent"
        end
        return false, "player_unavailable"
    end
    local service = PNC.UnifiedAIDebugService
    if not service or type(service.BuildSnapshot) ~= "function" then
        return false, "unified_ai_debug_unavailable"
    end
    ClientState.unifiedAIDebugAuthorized = true
    ClientState.unifiedAIDebug = service.BuildSnapshot(npcId, player)
    ClientState.unifiedAIDebugReason = nil
    ClientState.lastUnifiedAIDebugReceiveAt = Core.Now()
    return true
end

return Client
