-- Project Hoomans Event Extensions & PH-Specific Self-Registered Archetypes.
-- Extends all 10 Core starter archetypes with `extensions["ph.director"]`
-- (demeanor axes, raid weight bonus, scavenge bias, scene hints) and registers
-- legacy PH-specific archetypes into Core's single EventArchetypes registry.
-- Kahlua2-safe Lua 5.1.

local Archetypes = require "PsychopatzCore/WorldEvents/PsychopatzEventArchetypeRegistry"

PNC = PNC or {}
PNC.CoreWorldEventExtensions = PNC.CoreWorldEventExtensions or {}

local Ext = PNC.CoreWorldEventExtensions

local PH_CORE_EXTENSIONS = {
    food_crisis = {
        demeanor = { scarcityAnxiety = 22, moraleHope = -14, hostilityIrritability = 8, confidencePressure = 6 },
        raidWeightBonus = 0.20, scavengeBias = "food", sceneHint = "ration_queue",
    },
    agricultural_surplus = {
        demeanor = { moraleHope = 18, scarcityAnxiety = -14, confidencePressure = -6 },
        raidWeightBonus = -0.10, scavengeBias = "materials", sceneHint = "harvest_store",
    },
    water_crisis = {
        demeanor = { scarcityAnxiety = 20, moraleHope = -12, confidencePressure = 8 },
        raidWeightBonus = 0.15, scavengeBias = "water", sceneHint = "dry_cistern",
    },
    medical_outbreak = {
        demeanor = { griefStress = 16, vigilanceFear = 14, moraleHope = -16, confidencePressure = 12 },
        raidWeightBonus = -0.05, scavengeBias = "medical", sceneHint = "triage_camp",
    },
    post_raid_strain = {
        demeanor = { vigilanceFear = 20, griefStress = 14, hostilityIrritability = 10, moraleHope = -10 },
        raidWeightBonus = -0.15, scavengeBias = "ammo", sceneHint = "barricade_repair",
    },
    bandit_targeting = {
        demeanor = { vigilanceFear = 24, hostilityIrritability = 10, confidencePressure = 10, moraleHope = -8 },
        raidWeightBonus = 0.45, scavengeBias = "ammo", sceneHint = "bandit_roadblock",
    },
    trade_disruption = {
        demeanor = { scarcityAnxiety = 16, vigilanceFear = 10, moraleHope = -8 },
        raidWeightBonus = 0.15, scavengeBias = "materials", sceneHint = "road_hazard",
    },
    winter_freeze = {
        demeanor = { vigilanceFear = 12, moraleHope = -10, confidencePressure = 8 },
        raidWeightBonus = -0.10, scavengeBias = "food", sceneHint = "shelter_huddle",
    },
    trade_boom = {
        demeanor = { moraleHope = 16, scarcityAnxiety = -12, confidencePressure = -8 },
        raidWeightBonus = 0.10, scavengeBias = "materials", sceneHint = "busy_market",
    },
    relief_recovery = {
        demeanor = { moraleHope = 20, griefStress = -12, scarcityAnxiety = -10, confidencePressure = -8 },
        raidWeightBonus = -0.20, scavengeBias = "materials", sceneHint = "relief_handoff",
    },
}

local PH_EXTRA_ARCHETYPES = {
    {
        id = "bandit_bonanza",
        sourceMod = "ProjectHoomans",
        label = "Raider Surge",
        category = "security",
        allowedScopes = { "region", "faction", "settlement", "local_area" },
        weight = 14,
        durationHours = 60,
        cooldownHours = 108,
        severity = 0.78,
        semanticTags = { "raiders", "hostile", "security" },
        effects = {
            hostileActivityMultiplier = 1.75,
            travelRisk = 0.65,
            caravanRisk = 0.75,
            moralePressure = 0.35,
        },
        presentation = {
            headlineFallback = "Raider Surge in {scopeLabel}",
            factSummary = "Raider sightings and ambush activity have spiked along travel routes near {scopeLabel}.",
            radioChannel = "emergency",
            gossipTopic = "event.bandit_bonanza",
            importance = 4,
        },
        extensions = {
            ["ph.director"] = {
                demeanor = { vigilanceFear = 24, hostilityIrritability = 10, confidencePressure = 10, moraleHope = -8 },
                raidWeightBonus = 0.50, scavengeBias = "ammo", sceneHint = "raider_patrol",
            },
        },
    },
    {
        id = "severe_weather",
        sourceMod = "ProjectHoomans",
        label = "Severe Weather Front",
        category = "weather",
        allowedScopes = { "region", "faction", "settlement", "local_area" },
        allowPlayerBase = true,
        weight = 12,
        durationHours = 36,
        cooldownHours = 84,
        severity = 0.60,
        semanticTags = { "weather", "hazard", "shelter" },
        effects = {
            travelRisk = 0.45,
            scavengingYieldMultiplier = 0.80,
            moralePressure = 0.25,
        },
        presentation = {
            headlineFallback = "Severe Weather across {scopeLabel}",
            factSummary = "Severe weather is making travel and scavenging hazardous around {scopeLabel}.",
            radioChannel = "weather",
            gossipTopic = "event.severe_weather",
            importance = 3,
        },
        extensions = {
            ["ph.director"] = {
                demeanor = { vigilanceFear = 12, moraleHope = -10, confidencePressure = 8 },
                raidWeightBonus = -0.15, scavengeBias = "food", sceneHint = "storm_shelter",
            },
        },
    },
    {
        id = "epidemic",
        sourceMod = "ProjectHoomans",
        label = "Outbreak Wave",
        category = "resource",
        allowedScopes = { "region", "faction", "settlement", "local_area" },
        weight = 8,
        durationHours = 84,
        cooldownHours = 168,
        severity = 0.85,
        semanticTags = { "medical", "illness", "crisis" },
        effects = {
            medicalDemand = 0.75,
            moralePressure = 0.55,
            scavengingYieldMultiplier = 0.85,
            travelRisk = 0.30,
        },
        presentation = {
            headlineFallback = "Outbreak Wave in {scopeLabel}",
            factSummary = "Illness has been spreading across {scopeLabel}, straining medicine and morale.",
            radioChannel = "emergency",
            gossipTopic = "event.epidemic",
            importance = 4,
        },
        extensions = {
            ["ph.director"] = {
                demeanor = { griefStress = 16, vigilanceFear = 14, moraleHope = -16, confidencePressure = 12 },
                raidWeightBonus = -0.10, scavengeBias = "medical", sceneHint = "quarantine_ward",
            },
        },
    },
}

function Ext.Apply()
    Archetypes.EnsureBuiltins()
    for id, phSpec in pairs(PH_CORE_EXTENSIONS) do
        Archetypes.Extend(id, { extensions = { ["ph.director"] = phSpec } })
    end
    for i = 1, #PH_EXTRA_ARCHETYPES do
        local spec = PH_EXTRA_ARCHETYPES[i]
        if not Archetypes.Has(spec.id) then
            Archetypes.Register(spec.id, spec)
        else
            Archetypes.Extend(spec.id, { extensions = spec.extensions })
        end
    end
    Ext.applied = true
    return true
end

Ext.Apply()

return Ext
