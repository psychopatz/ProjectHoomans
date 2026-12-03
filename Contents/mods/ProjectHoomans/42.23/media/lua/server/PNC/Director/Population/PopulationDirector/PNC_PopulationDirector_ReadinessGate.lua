-- Reversible world-anchor readiness barrier for PopulationDirector.
-- Replaces permanent CORE_GENERATION_REQUIRED suppression latching with a
-- clean WAITING_WORLD_ANCHOR hold that drains automatically on OnSimulationReady.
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
local Log = PNC.PopulationLog

local Gate = Internal.ReadinessGate or {}
Internal.ReadinessGate = Gate

Gate.HeldRequests = Gate.HeldRequests or {}
Gate.HeldCount = Gate.HeldCount or 0
Gate.HoldEvents = Gate.HoldEvents or 0
Gate.LastNotReadyReason = Gate.LastNotReadyReason or nil
Gate._readinessSubscribed = Gate._readinessSubscribed == true

function Gate.IsReady()
    local readiness = PsychopatzCore and PsychopatzCore.WorldReadiness or nil
    if readiness and type(readiness.GetStage) == "function" then
        local stage = readiness.GetStage()
        if stage == "PERSISTENCE_LOADED" then
            Gate.LastNotReadyReason = "WAITING_WORLD_ANCHOR"
            return false, "WAITING_WORLD_ANCHOR"
        end
    end
    local coreWorld = PNC.CoreSurvivorWorldAdapter
    if coreWorld and type(coreWorld.CanCommitGeneratedPlans) == "function" then
        local ok, reason = coreWorld.CanCommitGeneratedPlans()
        if not ok then
            Gate.LastNotReadyReason = tostring(reason or "WAITING_WORLD_ANCHOR")
            return false, "WAITING_WORLD_ANCHOR", reason
        end
    end
    Gate.LastNotReadyReason = nil
    return true, "ready"
end

function Gate.Hold(kind, request, now, detail)
    if type(request) ~= "table" then return false end
    Gate.HeldRequests[#Gate.HeldRequests + 1] = {
        kind = kind,
        request = request,
        heldAt = tonumber(now) or 0,
        detail = tostring(detail or "WAITING_WORLD_ANCHOR"),
    }
    Gate.HeldCount = #Gate.HeldRequests
    Gate.HoldEvents = Gate.HoldEvents + 1
    if Log and Log.Info and Gate.HoldEvents == 1 then
        Log.Info("GENERATION_HELD_WAITING_ANCHOR", {
            kind = kind,
            sectorId = request.sectorId,
            detail = tostring(detail or "WAITING_WORLD_ANCHOR"),
        })
    end
    return true
end

function Gate.DrainHeld(now)
    local Queue = PNC.GenerationQueue
    local Sectors = PNC.PopulationSectors
    local drained = 0
    if #Gate.HeldRequests > 0 and Queue then
        for i = 1, #Gate.HeldRequests do
            local item = Gate.HeldRequests[i]
            Gate.HeldRequests[i] = nil
            if item and item.request then
                item.request.attempts = math.max(0, (tonumber(item.request.attempts) or 1) - 1)
                if type(Queue.Enqueue) == "function" then
                    Queue.Enqueue(item.kind, item.request, now)
                elseif type(Queue.Retry) == "function" then
                    Queue.Retry(item.request, now)
                end
                if Sectors and type(Sectors.ClearSuppression) == "function" then
                    Sectors.ClearSuppression(item.request.sectorId, item.kind)
                end
                drained = drained + 1
            end
        end
    end
    Gate.HeldCount = 0
    Gate.LastNotReadyReason = nil
    if Log and Log.Info and drained > 0 then
        Log.Info("GENERATION_HELD_DRAINED", { drained = drained })
    end
    return drained
end

function Gate.InstallReadinessListener()
    if Gate._readinessSubscribed then return true end
    local readiness = PsychopatzCore and PsychopatzCore.WorldReadiness or nil
    if not readiness or type(readiness.OnSimulationReady) ~= "function" then
        return false
    end
    Gate._readinessSubscribed = true
    readiness.OnSimulationReady("pnc.population_director.readiness_gate", function()
        local store = PNC.HoomansWorldView
        local now = store and type(store.WorldAgeHours) == "function" and store.WorldAgeHours() or 0
        Gate.DrainHeld(now)
        if Director.Initialized and type(Internal.ensureStarterPopulation) == "function" then
            Internal.ensureStarterPopulation(now, true)
        end
    end, 60)
    return true
end

function Gate.ResetForTests()
    for i = #Gate.HeldRequests, 1, -1 do
        Gate.HeldRequests[i] = nil
    end
    Gate.HeldCount = 0
    Gate.HoldEvents = 0
    Gate.LastNotReadyReason = nil
    return true
end

Gate.InstallReadinessListener()

return Gate
