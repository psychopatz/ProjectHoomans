-- Public diagnostics and metrics facade for PopulationDirector.
-- Kahlua2-safe Lua 5.1.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not (PsychopatzCore.RuntimeRole.HasServerAuthority
        and PsychopatzCore.RuntimeRole.HasServerAuthority()
        or PsychopatzCore.RuntimeRole.AllowsServerCode
        and PsychopatzCore.RuntimeRole.AllowsServerCode())
then return end

PNC = PNC or {}
PNC.PopulationDirector = PNC.PopulationDirector or {}
PNC.PopulationDirector.Internal = PNC.PopulationDirector.Internal or {}

local Director = PNC.PopulationDirector
local Internal = Director.Internal
local Sectors = PNC.PopulationSectors
local Queue = PNC.GenerationQueue
local Starter = PNC.StarterPopulation

function Director.GetMetrics()
    local desiredGroups, currentGroups, desiredSettlements, currentSettlements = 0, 0, 0, 0
    local active = 0
    for _, sector in ipairs(Sectors.ListRelevant()) do
        desiredGroups = desiredGroups + (sector.desiredGroups or 0)
        desiredSettlements = desiredSettlements + (sector.desiredSettlements or 0)
        currentGroups = currentGroups + sector.groupCount
        currentSettlements = currentSettlements + sector.settlementCount
        if sector.active then active = active + 1 end
    end
    local gate = Internal.ReadinessGate
    local seedEvt = PNC.WorldPopulation and PNC.WorldPopulation.Events
        and PNC.WorldPopulation.Events.WorldSeedCommitted or nil
    return {
        enabled = (Director.LastResolved or PNC.PopulationSandbox.Resolve()).enabled,
        paused = Director.Paused,
        players = #Sectors.PlayerPositions,
        activeSectors = active,
        desiredGroups = desiredGroups,
        currentGroups = currentGroups,
        groupDeficit = math.max(0, desiredGroups - currentGroups),
        desiredSettlements = desiredSettlements,
        currentSettlements = currentSettlements,
        settlementDeficit = math.max(0, desiredSettlements - currentSettlements),
        pendingGroups = Queue.Count("GROUP"),
        pendingSettlements = Queue.Count("SETTLEMENT"),
        heldWaitingAnchor = gate and gate.HeldCount or 0,
        worldSeedCommitted = seedEvt and seedEvt.IsCommitted() == true or false,
        bootstrapPhase = Director.BootstrapPhase,
        starter = Starter and Starter.GetDebugSnapshot
            and Starter.GetDebugSnapshot() or nil,
        startupGraceUntil = Director.StartupGraceUntil,
        indexMismatches = Sectors.Metrics.mismatches,
        queueHighWaterGroups = Queue.HighWater.GROUP,
        queueHighWaterSettlements = Queue.HighWater.SETTLEMENT,
        groupAttempts = PNC.GroupGenerator.Metrics.attempts,
        groupSuccesses = PNC.GroupGenerator.Metrics.successes,
        groupFailures = PNC.GroupGenerator.Metrics.failures,
        settlementAttempts = PNC.SettlementGenerator.Metrics.attempts,
        settlementSuccesses = PNC.SettlementGenerator.Metrics.successes,
        settlementFailures = PNC.SettlementGenerator.Metrics.failures,
        candidateEvaluations = PNC.SettlementCandidates.Metrics.evaluated,
        npcRecordsCreated = Director.Metrics.npcRecordsCreated,
        averageProcessingMS = Director.Metrics.processingRuns > 0
            and Director.Metrics.totalProcessingMS / Director.Metrics.processingRuns or 0,
        maxProcessingMS = Director.Metrics.maxProcessingMS,
    }
end

function Director.GetDiagnostics()
    local readiness = PsychopatzCore and PsychopatzCore.WorldReadiness or nil
    local gate = Internal.ReadinessGate
    local seedEvt = PNC.WorldPopulation and PNC.WorldPopulation.Events
        and PNC.WorldPopulation.Events.WorldSeedCommitted or nil
    local ready, readyReason, readyDetail = true, "ready", nil
    if gate and type(gate.IsReady) == "function" then
        ready, readyReason, readyDetail = gate.IsReady()
    end
    return {
        worldReadinessStage = readiness and readiness.GetStage and readiness.GetStage() or "UNMANAGED",
        generationReady = ready == true,
        generationReadinessReason = readyReason,
        generationReadinessDetail = readyDetail,
        heldRequests = gate and gate.HeldCount or 0,
        holdEvents = gate and gate.HoldEvents or 0,
        worldSeedCommitted = seedEvt and seedEvt.IsCommitted() == true or false,
        worldSeedSummary = seedEvt and seedEvt.GetSummary and seedEvt.GetSummary() or nil,
        metrics = Director.GetMetrics(),
    }
end

return Director
