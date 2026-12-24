if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Generator = PNC.GroupGenerator
local H = Generator.Internal
local Config = PNC.DirectorConfig.Population
local Sectors = PNC.PopulationSectors
local Locations = PNC.AbstractLocations
local Groups = PNC.AbstractGroups
local Store = PNC.HoomansWorldView
local Generation = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldGeneration"

function Generator.BuildPlan(request, context)
    request, context = request or {}, context or {}
    local resolved = context.resolved or PNC.PopulationSandbox.Resolve()
    local generationID, serial = Sectors.NextGenerationID("GROUP")
    local seed = Sectors.GenerationSeed(
        "GROUP",
        request.sectorId,
        serial,
        request.source
    )
    local groupType = Generator.ChooseArchetype(
        request.sectorId,
        context.worldAge,
        seed
    )
    local location, reason =
        H.ChooseLocation(request.sectorId, resolved, seed)
    if not location then return nil, reason end

    local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
    local popReg = sw and sw.PopulationRegistry or nil
    local popEntry = popReg and type(popReg.FindByGroupType) == "function"
        and popReg.FindByGroupType(groupType) or nil

    local minCount = (popEntry and popEntry.memberCount and popEntry.memberCount.min)
        or Config.GROUP_SIZE_MIN
    local maxCount = (popEntry and popEntry.memberCount and popEntry.memberCount.max)
        or Config.GROUP_SIZE_MAX
    local range = math.max(1, maxCount - minCount + 1)
    local memberCount = minCount + (seed % range)
    local factionArchID = (popEntry and popEntry.factionType)
        or Config.GROUP_FACTION_ARCHETYPES[groupType]
        or "refugee"
    local initialMission = (popEntry and popEntry.initialMission) or "SCAVENGE"

    local worldSeed = Sectors.WorldSeed()
    local plan
    plan, reason = Generation.BuildGroupPlan({
        worldSeed = worldSeed,
        sectorID = request.sectorId,
        serial = serial,
        source = request.source,
        factionArchetypeID = factionArchID,
        groupType = groupType,
        initialMission = initialMission,
        locationID = location.id,
        location = {
            x = location.x,
            y = location.y,
            z = location.z,
        },
        locationKind = location.type,
        memberCount = memberCount,
        createdAt = context.worldAge,
    })
    if not plan then return nil, reason end
    if popEntry then
        plan.populationEntryID = popEntry.id
    end
    if plan.generationID ~= generationID then
        return nil, "core_generation_id_mismatch"
    end
    return plan, "planned"
end

function Generator.Validate(plan, context)
    context = context or {}
    local resolved = context.resolved or PNC.PopulationSandbox.Resolve()
    if not plan or not plan.generationID then
        return false, "INVALID_PLAN"
    end
    if Sectors.IsCommitted(plan.generationID) then
        return false, "GENERATION_ID_DUPLICATE"
    end
    if not resolved.enabled or not resolved.groupsEnabled then
        return false, "GENERATION_DISABLED"
    end
    if #Groups.List() >= Config.HARD_MAX_ABSTRACT_GROUPS then
        return false, "HARD_CAP_REACHED"
    end
    if Sectors.CountAllGroups(plan.sectorID)
        >= Config.HARD_MAX_GROUPS_PER_SECTOR
    then
        return false, "SECTOR_HARD_CAP_REACHED"
    end
    local sector = Sectors.Get(plan.sectorID)
    if not sector or not sector.relevant then
        return false, "SECTOR_NOT_RELEVANT"
    end
    local now = tonumber(context.worldAge)
        or Store.WorldAgeHours()
    if now < (tonumber(
        sector.groupGenerationCooldownUntil
    ) or 0) then
        return false, "GENERATION_COOLDOWN"
    end
    local budget = PNC.PopulationBudget.Calculate(
        sector,
        context
    )
    if budget.groups.deficit <= 0 then
        return false, "NO_DEFICIT"
    end
    local location = Locations.Get(plan.locationID)
    if not location or not location.sourceSite then
        return false, "INVALID_LOCATION"
    end
    if Sectors.IDForPosition(location.x, location.y)
        ~= plan.sectorID
    then
        return false, "WRONG_SECTOR"
    end
    if Sectors.LivePlayerDistance(location.x, location.y)
        < resolved.minPlayerGenerationDistance
    then
        return false, "PLAYER_TOO_CLOSE"
    end
    if not PNC.FactionArchetypes.Get(
        plan.factionArchetypeID
    ) then
        return false, "INVALID_FACTION"
    end
    return true, "VALID"
end
