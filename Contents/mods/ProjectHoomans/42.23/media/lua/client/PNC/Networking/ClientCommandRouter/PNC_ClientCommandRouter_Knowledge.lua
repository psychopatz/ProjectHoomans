-- Inbound knowledge and identity command composition root.

local Internal = PNC.Client.Internal
local Const = PNC.Const
local ClientState = PNC.Network.ClientState
do -- [folded from PNC_ClientCommandRouter_KnowledgeMemory]
-- Optional knowledge-memory integration boundary.

local Internal = PNC.Client.Internal
local Memory = Internal.KnowledgeMemory or {}
Internal.KnowledgeMemory = Memory

function Memory.GetPipeline()
    if PNC.PBrainZ and PNC.PBrainZ.Memory then
        return PNC.PBrainZ.Memory
    end
    local ok = pcall(require,
        "PNC/Integrations/PBrainZ/PNC_PBrainZ_Memory")
    return ok and PNC.PBrainZ and PNC.PBrainZ.Memory or nil
end

function Memory.QueueSnapshotMemoryPrimitives(snapshot)
    local memory = Memory.GetPipeline()
    if memory and memory.EnqueueSnapshotPrimitives
        and snapshot and snapshot.memory_primitives
    then
        memory.EnqueueSnapshotPrimitives(snapshot.memory_primitives)
    end
end

function Memory.EnqueueFirstMeeting(npcID, displayName, requestID)
    local memory = Memory.GetPipeline()
    if memory and memory.EnqueueFirstMeeting then
        return memory.EnqueueFirstMeeting(npcID, displayName, requestID)
    end
    return nil, nil
end
end
require "PNC/Networking/ClientCommandRouter/PNC_ClientCommandRouter_KnowledgeState"
require "PNC/Networking/ClientCommandRouter/PNC_ClientCommandRouter_KnowledgePresentationState"
local KnowledgeState = Internal.KnowledgeState

local function clearPendingBootstrap()
    ClientState.pendingBootstrap = nil
end

local function rejectBootstrapStream(reason)
    clearPendingBootstrap()
    ClientState.bootstrapState = "error"
    ClientState.bootstrapReason = reason or "invalid_bootstrap_stream"
end

Internal.RegisterServerCommand(Const.CMD_NPC_KNOWLEDGE, function(args)
    Internal.ApplyNPCKnowledgeSnapshot(args.snapshot, args.reason)
end)

require "PNC/Networking/ClientCommandRouter/PNC_ClientCommandRouter_KnowledgeBootstrap"
local bootstrapDependencies = {
    clearPending = clearPendingBootstrap,
    reject = rejectBootstrapStream,
    isStale = KnowledgeState.IsStaleKnowledge,
    projectionIsCurrent = KnowledgeState.ProjectionIsCurrent,
}

Internal.RegisterServerCommand(Const.CMD_PLAYER_BOOTSTRAP, function(args)
    Internal.HandlePlayerBootstrap(args, bootstrapDependencies)
end)

Internal.RegisterServerCommand(Const.CMD_NPC_PRESENTATION, function(args)
    Internal.ApplyNPCPresentation(args)
end)

require "PNC/Networking/ClientCommandRouter/PNC_ClientCommandRouter_KnowledgeDisclosure"
do -- [folded from PNC_ClientCommandRouter_KnowledgeDebug]
-- Client delivery of authorized knowledge diagnostics.

local Internal = PNC.Client.Internal
local Const = PNC.Const
local Core = PNC.Core
local ClientState = PNC.Network.ClientState

Internal.RegisterServerCommand(Const.CMD_KNOWLEDGE_DEBUG, function(args)
    if args.profileRequestID then
        if PNC.CharacterWindow and PNC.CharacterWindow.ReceiveDebugProfile then
            local snapshot = args.authorized == true and args.snapshot or nil
            PNC.CharacterWindow.ReceiveDebugProfile(args.profileRequestID, snapshot)
        end
        return
    end
    ClientState.knowledgeDebugAuthorized = args.authorized == true
    ClientState.knowledgeDebug = args.snapshot
    ClientState.knowledgeDebugReason = args.reason
    ClientState.lastKnowledgeDebugReceiveAt = Core.Now()
    if PNC.KnowledgeDebugUI and PNC.KnowledgeDebugUI.ReceiveSnapshot then
        PNC.KnowledgeDebugUI.ReceiveSnapshot(args.snapshot)
    end
    if args.snapshot and args.snapshot.npcID
        and PNC.Client and PNC.Client.RequestNPCKnowledge
    then
        PNC.Client.RequestNPCKnowledge(args.snapshot.npcID)
    end
end)
end
return PNC.Client
