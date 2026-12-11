if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not (PsychopatzCore.RuntimeRole.HasServerAuthority
        and PsychopatzCore.RuntimeRole.HasServerAuthority()
        or PsychopatzCore.RuntimeRole.AllowsServerCode
        and PsychopatzCore.RuntimeRole.AllowsServerCode())
then return end

local Server = PNC.Server
local H = Server.Internal
local Core = PNC.Core
local Const = PNC.Const
local Registry = PNC.Registry
local BodyLifecycle = PNC.BodyLifecycle
local PlayerCharacterLifecycle = PNC.PlayerCharacterLifecycle
local CommandRouter = PNC.ServerCommandRouter or {
    Handle = function() return false end,
}

H._persistenceLoaded = H._persistenceLoaded == true
H._worldAnchored = H._worldAnchored == true
H._simulationReady = H._simulationReady == true
H._readinessBound = H._readinessBound == true

function H.OnClientCommand(module, command, player, args)
    if module ~= Const.MODULE then
        return
    end

    if CommandRouter.Handle(command, player, args) then
        return
    end
end

function H.LoadServerPersistence()
    if H._persistenceLoaded then return true end
    H._persistenceLoaded = true

    -- The payload budget guard wraps the engine send function, which can only
    -- be verified once the server socket exists.
    local network = PNC.Network
    if network and network.InstallSendGuard then
        network.InstallSendGuard()
    end
    Registry.Load()
    if PNC.NPCKnowledge and PNC.NPCKnowledge.Load then
        PNC.NPCKnowledge.Load()
    end
    if PNC.Factions and PNC.Factions.Load then
        PNC.Factions.Load()
    end
    if PNC.Communities and PNC.Communities.Load then
        PNC.Communities.Load()
    end
    if PNC.ColonyStorageRepository and PNC.ColonyStorageRepository.Load then
        PNC.ColonyStorageRepository.Load()
    end
    if PNC.LumberService and PNC.LumberService.Load then
        PNC.LumberService.Load(true)
    end
    if PNC.HoomansWorldView and PNC.HoomansWorldView.Load then
        PNC.HoomansWorldView.Load()
    end
    if PNC.CompanionVehicle and PNC.CompanionVehicle.AuditLoadedReservations then
        -- Vehicle reservation markers are durable. Rehydrate passenger state
        -- before startup body cleanup so a relog cannot rebind an NPC body
        -- that belongs inside a car.
        PNC.CompanionVehicle.AuditLoadedReservations(Core.Now(), true)
    end
    if BodyLifecycle and BodyLifecycle.RunStartupBodyCleanupNow then
        BodyLifecycle.RunStartupBodyCleanupNow(
            Core.Now(),
            "server_started",
            true
        )
    end
    if BodyLifecycle and BodyLifecycle.AuditLoadedBodies then
        BodyLifecycle.AuditLoadedBodies(Core.Now(), true)
    end
    return true
end

function H.ReconcileAnchoredWorld(context)
    if H._worldAnchored then return true end
    H._worldAnchored = true

    local bootstrapServer = PsychopatzCore
        and PsychopatzCore.SurvivorWorldBootstrapServer or nil
    if bootstrapServer and type(bootstrapServer.EnsureRuntime) == "function" then
        bootstrapServer.EnsureRuntime(type(context) == "table" and {
            anchor = context.anchor,
            player = context.player,
        } or nil)
    end

    if PNC.Persistence
        and PNC.Persistence.CoreProvider
        and type(PNC.Persistence.CoreProvider.RestoreActiveCoreActors) == "function"
        and PsychopatzCore
    then
        local restored, restoreStatus =
            PNC.Persistence.CoreProvider.RestoreActiveCoreActors(PsychopatzCore)
        if PNC.Core and PNC.Core.LogInfo then
            PNC.Core.LogInfo(
                "PNC Core active actor restore count=" .. tostring(restored)
                    .. " status=" .. tostring(restoreStatus)
            )
        end
    end

    local extensions = PNC.SurvivorWorldExtensions
    if extensions and extensions.Active ~= true
        and type(extensions.ActivateCutover) == "function"
    then
        local cutoverOk, cutoverReason = extensions.ActivateCutover()
        if not cutoverOk and PNC.Core and PNC.Core.LogWarn then
            PNC.Core.LogWarn(
                "PNC SurvivorWorldExtensions cutover failed reason="
                    .. tostring(cutoverReason or "unknown")
            )
        end
    end

    -- Core is the canonical SurvivorWorld owner. Reconcile the Hoomans
    -- provider view only after registries loaded AND Core world is anchored.
    local worldAdapter = PNC.CoreSurvivorWorldAdapter
    if worldAdapter
        and type(worldAdapter.ReconcileExistingWorld) == "function"
    then
        local report, reconcileReason =
            worldAdapter.ReconcileExistingWorld()
        if not report and PNC.Core and PNC.Core.LogWarn then
            PNC.Core.LogWarn(
                "PNC Core SurvivorWorld startup reconciliation deferred"
                    .. " reason=" .. tostring(reconcileReason or "unknown")
            )
        elseif report and #report.failures > 0
            and PNC.Core and PNC.Core.LogWarn
        then
            PNC.Core.LogWarn(
                "PNC Core SurvivorWorld startup reconciliation partial"
                    .. " failures=" .. tostring(#report.failures)
            )
        end
    end
    if PNC.UniqueNPCRegistry and PNC.UniqueNPCRegistry.Reconcile then
        PNC.UniqueNPCRegistry.Reconcile()
    end
    if PNC.Factions and PNC.Factions.ReconcileTerritorialLooterFactions then
        PNC.Factions.ReconcileTerritorialLooterFactions()
    end
    return true
end

function H.ActivateSimulation(context)
    if H._simulationReady then return true end
    H._simulationReady = true

    if PNC.WorldDirector and PNC.WorldDirector.Initialize then
        PNC.WorldDirector.Initialize(true)
    end
    -- Run player-character lifecycle & starting-companion grants only after
    -- startup body cleanup, Core actor restore, and world reconciliation are
    -- complete so newly spawned companions materialize cleanly and are not
    -- double-restored by RestoreActiveCoreActors.
    if PlayerCharacterLifecycle
        and PlayerCharacterLifecycle.OnServerStarted
    then
        PlayerCharacterLifecycle.OnServerStarted(Core.Now())
    end
    Core.LogInfo("PNC server simulation active.")
    return true
end

function H.OnServerStarted()
    local readiness = PsychopatzCore and PsychopatzCore.WorldReadiness or nil
    if readiness and type(readiness.MarkPersistenceLoaded) == "function" then
        H.BindReadiness()
        readiness.MarkPersistenceLoaded({ trigger = "PNC_Server_Lifecycle.OnServerStarted" })
        Core.LogInfo("PNC server started (stage=" .. tostring(readiness.GetStage()) .. ").")
        return
    end
    H.LoadServerPersistence()
    H.ReconcileAnchoredWorld()
    H.ActivateSimulation()
    Core.LogInfo("PNC server started.")
end

function H.BindReadiness()
    if H._readinessBound then return true end
    local readiness = PsychopatzCore and PsychopatzCore.WorldReadiness or nil
    if not readiness or type(readiness.OnPersistenceLoaded) ~= "function" then
        return false
    end
    H._readinessBound = true
    readiness.OnPersistenceLoaded("pnc.server_lifecycle.persistence", function()
        H.LoadServerPersistence()
    end, 30)
    readiness.OnWorldAnchored("pnc.server_lifecycle.anchored", function(ctx)
        H.ReconcileAnchoredWorld(ctx)
    end, 40)
    readiness.OnSimulationReady("pnc.server_lifecycle.simulation", function(ctx)
        H.ActivateSimulation(ctx)
    end, 40)
    return true
end

function H.ResetLifecycleForTests()
    H._persistenceLoaded = false
    H._worldAnchored = false
    H._simulationReady = false
    return true
end

H.BindReadiness()

local serverTick = Server.OnTick
if PNC.ProfilerIntegration and PNC.ProfilerIntegration.WrapServerTick then
    serverTick = PNC.ProfilerIntegration.WrapServerTick(serverTick)
    Server.OnTick = serverTick
end
Events.OnTick.Add(serverTick)
Events.OnClientCommand.Add(H.OnClientCommand)
Events.OnServerStarted.Add(H.OnServerStarted)
if Events and Events.OnResetLua and type(Events.OnResetLua.Add) == "function" then
    Events.OnResetLua.Add(H.ResetLifecycleForTests)
end
if Events and Events.OnMainMenuEnter and type(Events.OnMainMenuEnter.Add) == "function" then
    Events.OnMainMenuEnter.Add(H.ResetLifecycleForTests)
end
