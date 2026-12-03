if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.PopulationDirector = PNC.PopulationDirector or {}
PNC.PopulationDirector.Internal =
    PNC.PopulationDirector.Internal or {}

local Director = PNC.PopulationDirector
local Internal = Director.Internal
local Config = PNC.DirectorConfig.Population
local Store = PNC.HoomansWorldView
local Sectors = PNC.PopulationSectors
local Queue = PNC.GenerationQueue
local Log = PNC.PopulationLog
local Starter = PNC.StarterPopulation
local reconcile = Internal.reconcile
local processQueues = Internal.processQueues
local ensureStarterPopulation = Internal.ensureStarterPopulation

function Director.RequestReconciliation(kind, sectorID, now)
    now = tonumber(now) or Store.WorldAgeHours()
    if sectorID then Sectors.MarkRelevant(sectorID, true) end
    return reconcile(kind == "SETTLEMENT" and "SETTLEMENT" or "GROUP",
        now, Config.RECONCILE_SECTOR_BUDGET)
end

function Director.ProcessQueues(now) return processQueues(now or Store.WorldAgeHours()) end

function Director.Pump(now)
    if not Director.Initialized then Director.Initialize() end
    return ensureStarterPopulation(tonumber(now) or Store.WorldAgeHours(), false)
end

function Director.ProcessStarterPopulation(now)
    return ensureStarterPopulation(tonumber(now) or Store.WorldAgeHours(), true)
end

function Director.SetPaused(paused)
    Director.Paused = paused == true
    Log.Info("PAUSE_CHANGED", { paused = Director.Paused })
    return Director.Paused
end

function Director.ClearCooldown(sectorID, kind)
    local state = Sectors.Ensure(sectorID)
    if not state then return false, "invalid_sector" end
    if kind == "SETTLEMENT" then state.settlementGenerationCooldownUntil = 0
    else state.groupGenerationCooldownUntil = 0 end
    Store.Touch("population_cooldown_cleared")
    Log.Info("COOLDOWN_CLEARED", { kind = kind or "GROUP",
        sectorId = sectorID })
    return true, "cooldown_cleared"
end
