-- Central accessors for Project Hoomans sandbox rules.

PNC = PNC or {}
PNC.Sandbox = PNC.Sandbox or {}

local Settings = PNC.Sandbox
local Core = PNC.Core

local function projectVars()
    return SandboxVars and SandboxVars.ProjectHoomans or nil
end

local function pregameSandboxValue(key)
    if type(SandboxOptions) ~= "table" and type(SandboxOptions) ~= "userdata" then
        return nil
    end
    local getter = SandboxOptions.getInstance
    if type(getter) ~= "function" then return nil end
    local ok, inst = pcall(getter)
    if not ok or not inst or type(inst.getOptionByName) ~= "function" then
        return nil
    end
    local optOk, opt = pcall(inst.getOptionByName, inst, "ProjectHoomans." .. tostring(key))
    if not optOk or not opt or type(opt.getValue) ~= "function" then
        return nil
    end
    local valOk, val = pcall(opt.getValue, opt)
    if not valOk then return nil end
    return val
end

function Settings.GetBoolean(key, fallback)
    local vars = projectVars()
    if vars and vars[key] ~= nil then
        return vars[key] == true
    end
    local pregame = pregameSandboxValue(key)
    if pregame ~= nil then
        return pregame == true
    end
    return fallback == true
end

function Settings.GetNumber(key, fallback, minimum, maximum)
    local vars = projectVars()
    local raw = vars and vars[key]
    if raw == nil then
        raw = pregameSandboxValue(key)
    end
    local value = tonumber(raw)
    if value == nil then value = tonumber(fallback) or 0 end
    if minimum ~= nil then value = math.max(tonumber(minimum) or value, value) end
    if maximum ~= nil then value = math.min(tonumber(maximum) or value, value) end
    return value
end

local function populationOption(key)
    return Settings.GetNumber(key, 4, 1, 6)
end

function Settings.NPCPopulation()
    return populationOption("NPCPopulation")
end

function Settings.SettlementDensity()
    return populationOption("SettlementDensity")
end

function Settings.RoamingGroupDensity()
    return populationOption("RoamingGroupDensity")
end

function Settings.PopulationRegeneration()
    return populationOption("PopulationRegeneration")
end

function Settings.SettlementRegeneration()
    return populationOption("SettlementRegeneration")
end

function Settings.MultiplayerPopulationScaling()
    return populationOption("MultiplayerPopulationScaling")
end

function Settings.PopulationGenerationDistance()
    return populationOption("PopulationGenerationDistance")
end

function Settings.CompanionAmmoRealismEnabled()
    -- Preserve the original key so existing sandbox presets and saves keep
    -- their configured value.
    return Settings.GetBoolean("NPCAmmoConsumption", false)
end

function Settings.NPCWeaponDamageEnabled()
    return Settings.GetBoolean("EnableWeaponDamage", true)
end

function Settings.NPCDamageDealtMultiplier()
    return Settings.GetNumber("NPCDamageDealtMultiplier", 1, 0, 10)
end

function Settings.NPCCarryCapacityMultiplier()
    return Settings.GetNumber("NPCCarryCapacityMultiplier", 1.0, 0.5, 10.0)
end

function Settings.NPCPlayerWoundsEnabled()
    return Settings.GetBoolean("NPCPlayerWounds", true)
end

function Settings.NPCAmmoConsumptionEnabled()
    return Settings.GetBoolean("NPCAmmoConsumption", false)
end

function Settings.NPCWeaponConditionLossEnabled()
    return Settings.GetBoolean("NPCWeaponConditionLoss", false)
end

function Settings.NPCCorpseLowDurabilityLootEnabled()
    return Settings.GetBoolean("NPCCorpseLowDurabilityLoot", true)
end

function Settings.NPCCorpseLootMaxDurabilityPercent()
    return Settings.GetNumber("NPCCorpseLootMaxDurabilityPercent", 5, 1, 100)
end

function Settings.NPCSupplyTransactionLoggingEnabled()
    return Settings.GetBoolean("NPCSupplyTransactionLogging", false)
end

function Settings.ComponentDeconstructionRefundPercent()
    return Settings.GetNumber("ComponentDeconstructionRefundPercent", 50, 0, 100)
end

function Settings.ConstructionCancellationRefundMultiplier()
    return Settings.GetNumber("ConstructionCancellationRefundMultiplier", 1.0,
        0, 2)
end

function Settings.RadioDiscoveryEnabled()
    return Settings.GetBoolean("RadioDiscoveryEnabled", true)
end

function Settings.RadioDiscoveryCooldownHours()
    return Settings.GetNumber("RadioDiscoveryCooldownMinutes", 30, 1, 1440)
        / 60
end

function Settings.RadioDiscoverySignalChance()
    return Settings.GetNumber("RadioDiscoverySignalChance", 100, 0, 100)
end

function Settings.RadioDiscoveryLineSpacingSeconds()
    return Settings.GetNumber("RadioDiscoveryLineSpacingSeconds", 2, 0, 10)
end

function Settings.RadioAmbientEnabled()
    return Settings.GetBoolean("RadioAmbientEnabled", true)
end

function Settings.RadioAmbientIntervalSeconds()
    return Settings.GetNumber("RadioAmbientIntervalSeconds", 90, 30, 600)
end

function Settings.RadioAmbientChance()
    return Settings.GetNumber("RadioAmbientChance", 65, 0, 100)
end

-- Ambient NPC chatter pacing: 1 = Quiet, 2 = Cinematic (default), 3 = Lively.
function Settings.ChatterDensity()
    local vars = projectVars()
    local mode = math.floor(tonumber(vars and vars.ChatterDensity) or 2)
    if mode < 1 or mode > 3 then mode = 2 end
    return mode
end

function Settings.ChatterDensityProfile()
    local mode = Settings.ChatterDensity()
    if mode == 1 then return "quiet" end
    if mode == 3 then return "lively" end
    return "cinematic"
end

function Settings.PlayerOwnedNPCNeedMortalityEnabled()
    return Settings.GetBoolean("PlayerOwnedNPCNeedMortality", true)
end

-- One world-wide mode keeps the hot path branch predictable and avoids
-- storing a mode flag on each NPC.  1 is the cheap hunger/thirst model; 2
-- enables the player-shaped calorie, macro, and weight simulation.
function Settings.PlayerOwnedNPCNutritionMode()
    local vars = projectVars()
    local mode = math.floor(tonumber(vars and vars.PlayerOwnedNPCNutritionMode) or 1)
    return mode == 2 and "realism" or "simple"
end

function Settings.PlayerOwnedNPCNutritionRealismEnabled()
    return Settings.PlayerOwnedNPCNutritionMode() == "realism"
end

function Settings.MobileGroupAccidentChance(groupType)
    local defaults = { REFUGEE = 30, LOOTER = 10, TRADER = 1 }
    local keys = {
        REFUGEE = "RefugeeAccidentDeathChance",
        LOOTER = "LooterAccidentDeathChance",
        TRADER = "CaravanAccidentDeathChance",
    }
    groupType = string.upper(tostring(groupType or ""))
    local key = keys[groupType]
    if not key then return 0 end
    return Settings.GetNumber(key, defaults[groupType], 0, 100)
end

function Settings.RefugeeAccidentDeathChance()
    return Settings.GetNumber("RefugeeAccidentDeathChance", 30, 0, 100)
end

function Settings.LooterAccidentDeathChance()
    return Settings.GetNumber("LooterAccidentDeathChance", 10, 0, 100)
end

function Settings.CaravanAccidentDeathChance()
    return Settings.GetNumber("CaravanAccidentDeathChance", 1, 0, 100)
end

function Settings.MobileSettlementAIJoinChance()
    return Settings.GetNumber("MobileSettlementAIJoinChance", 35, 0, 100)
end

function Settings.ZombiesTargetDownedNPC()
    return Settings.GetBoolean("ZombiesTargetDownedNPC", false)
end

function Settings.CanZombieTargetRecord(record, now)
    local health = record and record.health or nil
    local protectionUntil = tonumber(health and health.reviveProtectionUntil) or 0
    local livePresence = PNC.Const and PNC.Const.PRESENCE_LIVE or nil
    -- The downed-target preference only applies to living records.  A corpse
    -- can retain an incapacitated health snapshot while its registry state has
    -- already transitioned to dead/corpse, so that snapshot must never reopen
    -- the zombie target gate.
    if not record
        or record.alive == false
        or health and health.state == "dead"
        or livePresence
            and record.presenceState ~= nil
            and record.presenceState ~= livePresence
    then
        return false
    end
    if protectionUntil > 0 then
        now = tonumber(now) or Core.Now()
        if now < protectionUntil then
            return false
        end
    end
    return not health
        or health.state ~= "incapacitated"
        or Settings.ZombiesTargetDownedNPC()
end

function Settings.OffCameraColonistSOSChance()
    return Settings.GetNumber("OffCameraColonistSOSChance", 70.0, 0.0, 100.0)
end

function Settings.OffCameraColonistSOSItemLossPercent()
    return Settings.GetNumber("OffCameraColonistSOSItemLossPercent", 50.0, 0.0, 100.0)
end

function Settings.WorldNPCShareLooters()
    return Settings.GetNumber("WorldNPCShareLooters", 0.35, 0.0, 1.0)
end

function Settings.WorldNPCShareScavengers()
    return Settings.GetNumber("WorldNPCShareScavengers", 0.25, 0.0, 1.0)
end

function Settings.WorldNPCShareRefugees()
    return Settings.GetNumber("WorldNPCShareRefugees", 0.20, 0.0, 1.0)
end

function Settings.WorldNPCShareTraders()
    return Settings.GetNumber("WorldNPCShareTraders", 0.20, 0.0, 1.0)
end

-- Auto-normalized world NPC share weights slicing the total wild NPC cap.
-- Player-owned NPCs (including former player colonists who turn into refugees)
-- are strictly excluded from these spawner quotas.
function Settings.WorldNPCShareWeights()
    local raw = {
        LOOTER = Settings.WorldNPCShareLooters(),
        SCAVENGER = Settings.WorldNPCShareScavengers(),
        REFUGEE = Settings.WorldNPCShareRefugees(),
        TRADER = Settings.WorldNPCShareTraders(),
    }
    local sum = raw.LOOTER + raw.SCAVENGER + raw.REFUGEE + raw.TRADER
    if sum <= 0.0001 then
        return { LOOTER = 0.35, SCAVENGER = 0.25, REFUGEE = 0.20, TRADER = 0.20 }
    end
    return {
        LOOTER = raw.LOOTER / sum,
        SCAVENGER = raw.SCAVENGER / sum,
        REFUGEE = raw.REFUGEE / sum,
        TRADER = raw.TRADER / sum,
    }
end

function Settings.StartingCompanionBudgetMode()
    local mode = math.floor(Settings.GetNumber("StartingCompanionBudgetMode", 1, 1, 2))
    return mode == 2 and "unlimited" or "balanced"
end

function Settings.StartingCompanionBudgetEnabled()
    return Settings.StartingCompanionBudgetMode() == "balanced"
end

function Settings.StartingCompanionPoints()
    return math.floor(Settings.GetNumber("StartingCompanionPoints", 8, 0, 50))
end

function Settings.StartingCompanionMaxNegTraitPoints()
    return math.floor(Settings.GetNumber("StartingCompanionMaxNegTraitPoints", 8, 0, 30))
end

function Settings.StartingCompanionMaxSkillLevel()
    return math.floor(Settings.GetNumber("StartingCompanionMaxSkillLevel", 6, 1, 10))
end

function Settings.StartingCompanionGearBudget()
    return math.floor(Settings.GetNumber("StartingCompanionGearBudget", 250, 0, 5000))
end

function Settings.StartingCompanionSharedGearBudget()
    return Settings.GetBoolean("StartingCompanionSharedGearBudget", true)
end

function Settings.StartingCompanionKeepUnspentCash()
    return Settings.GetBoolean("StartingCompanionKeepUnspentCash", true)
end

require "PNC/Core/Base/PNC_Sandbox_Health"
