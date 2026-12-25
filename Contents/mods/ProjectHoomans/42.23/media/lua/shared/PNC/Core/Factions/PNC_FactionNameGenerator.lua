-- Thin delegation adapter to PsychopatzCore.FactionNames (single unified pipeline).
-- Preserves the PNC.FactionNameGenerator API with zero duplicated logic or pools.
-- Kahlua2-safe Lua 5.1.

local CoreNames = require "PsychopatzCore/Actors/PsychopatzFactionNames"

PNC = PNC or {}
PNC.FactionNameGenerator = PNC.FactionNameGenerator or {}

local Generator = PNC.FactionNameGenerator

function Generator.RegisterPool(archetypeID, pool)
    return CoreNames.RegisterPool(archetypeID, pool)
end

function Generator.GetPool(archetypeID)
    return CoreNames.GetPool(archetypeID)
end

function Generator.ListPools()
    return CoreNames.ListPools()
end

function Generator.GenerateFactionName(archetypeID, seed, options)
    return CoreNames.GenerateFactionName(archetypeID, seed, options)
end

function Generator.GenerateCommunityName(archetypeID, factionName, seed, options)
    return CoreNames.GenerateCommunityName(archetypeID, factionName, seed, options)
end

function Generator.BuildShortName(fullName)
    return CoreNames.BuildShortName(fullName)
end

function Generator.BuildTag(fullName)
    return CoreNames.BuildTag(fullName)
end

function Generator.BuildIdentity(archetypeID, seed, options)
    return CoreNames.BuildIdentity(archetypeID, seed, options)
end

function Generator.IsLegacyFallbackName(name)
    return CoreNames.IsLegacyFallbackName(name)
end

function Generator.Seed(value)
    return CoreNames.Seed(value)
end

return Generator
