local T = require "tests/support/test"

local SHARED = T.path("ProjectHoomans", "shared", "PNC/Core/")
local DIRECTOR = T.path("ProjectHoomans", "server", "PNC/Director/")
local POP = DIRECTOR .. "Population/"

local worldHour = 100
local modData = {}
local players = {}
local directorLogLines = {}
function isClient() return false end
function isServer() return true end
function getCell() return nil end
WorldGenParams = { INSTANCE = {
    getSeedString = function() return "PNC-TEST-WORLD-SEED" end,
} }
function getGameTime()
    return { getWorldAgeHours = function() return worldHour end }
end
Events = { OnInitGlobalModData = { Add = function() end },
    OnSave = { Add = function() end } }
ModData = { getOrCreate = function(key)
    modData[key] = modData[key] or {}
    return modData[key]
end }
SandboxVars = { ProjectHoomans = {
    NPCPopulation = 4, SettlementDensity = 4, RoamingGroupDensity = 4,
    PopulationRegeneration = 4, SettlementRegeneration = 4,
    MultiplayerPopulationScaling = 4, PopulationGenerationDistance = 4,
} }

PNC = {
    Core = {
        IsAuthority = function() return true end,
        DeepCopy = function(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, item in pairs(value) do output[key] = PNC.Core.DeepCopy(item) end
            return output
        end,
        Distance = function(x1, y1, x2, y2)
            local dx, dy = x2 - x1, y2 - y1
            return math.sqrt(dx * dx + dy * dy)
        end,
        ForEachPlayer = function(callback)
            for _, player in ipairs(players) do callback(player) end
        end,
        LogInfo = function(message)
            directorLogLines[#directorLogLines + 1] = tostring(message)
        end,
        LogWarn = function(message)
            directorLogLines[#directorLogLines + 1] = tostring(message)
        end,
    },
    Const = { PRESENCE_LIVE = "live", PRESENCE_ABSTRACT = "abstract" },
    Registry = { Data = {} },
    SpatialIndex = { UpdateNPC = function() end },
    GroupNeeds = { Ensure = function()
        return { hunger = 80, hydration = 80, fatigue = 80 }
    end },
}
function PNC.Registry.Get(id) return PNC.Registry.Data[id] end
function PNC.Registry.GetLiveZombie() return nil end
function PNC.Registry.MarkDirty() return true end

local factionSerial, communitySerial, npcSerial = 0, 0, 0
local lastMobileSpec, lastCommunitySpec
local factions, communities = {}, {}
PNC.FactionArchetypes = { Get = function(id)
    return ({ settler = true, trader = true, refugee = true, looter = true })[id]
        and { id = id } or nil
end, GetDefaultRole = function() return "resident" end }
PNC.Factions = {}
function PNC.Factions.EnsureLoaded() return true end
function PNC.Factions.Create(spec)
    factionSerial = factionSerial + 1
    local id = spec.id
        or ("faction_population_" .. factionSerial)
    factions[id] = { id = id, name = spec.name, archetypeID = spec.archetypeID,
        status = "active", memberIDs = {}, tags = spec.tags or {} }
    return true, "created", PNC.Core.DeepCopy(factions[id])
end
function PNC.Factions.Get(id)
    return factions[id] and PNC.Core.DeepCopy(factions[id]) or nil
end
function PNC.Factions.List()
    local output = {}
    for _, faction in pairs(factions) do output[#output + 1] = PNC.Core.DeepCopy(faction) end
    return output
end
function PNC.Factions.IsMobileGroup(value)
    local faction = type(value) == "table" and value or factions[value]
    return faction and faction.mobile and faction.mobile.active == true or false
end
function PNC.Factions.ClearMobileGroup(id)
    if factions[id] then factions[id].mobile = nil end
    return true
end
function PNC.Factions.RemoveNPC(id, npcID)
    if factions[id] then factions[id].memberIDs[npcID] = nil end
    return true
end
function PNC.Factions.Destroy(id) factions[id] = nil return true end
function PNC.Factions.GetByArchetype() return {} end

PNC.Communities = {}
function PNC.Communities.EnsureLoaded() return true end
function PNC.Communities.List()
    local output = {}
    for _, value in pairs(communities) do output[#output + 1] = PNC.Core.DeepCopy(value) end
    return output
end
function PNC.Communities.Get(id)
    return communities[id] and PNC.Core.DeepCopy(communities[id]) or nil
end
function PNC.Communities.GetForFaction(id)
    local output = {}
    for _, value in pairs(communities) do
        if value.factionID == id then output[#output + 1] = PNC.Core.DeepCopy(value) end
    end
    return output
end
function PNC.Communities.GetSite() return nil end
function PNC.Communities.ListSites()
    local output = {}
    for _, value in pairs(communities) do output[#output + 1] = value.site end
    return output
end
function PNC.Communities.BuildSiteID(site)
    return site.id or "site_meta_" .. tostring(math.floor(site.home.x))
        .. "_" .. tostring(math.floor(site.home.y))
end

T.load(SHARED .. "Factions/PNC_FactionNameGenerator.lua")
T.load(SHARED .. "Director/PNC_DirectorConfig.lua")
T.load(SHARED .. "Director/PNC_AbstractWorldTypes.lua")
T.load(SHARED .. "Scheduling/PNC_Scheduler.lua")
T.load(SHARED .. "Base/PNC_Sandbox.lua")
T.load(DIRECTOR .. "PNC_HoomansWorldView.lua")
T.load(DIRECTOR .. "PNC_AbstractLocationManager.lua")
T.load(DIRECTOR .. "PNC_AbstractGroupManager.lua")
T.load(POP .. "PNC_PopulationSandbox.lua")
T.load(POP .. "PNC_PopulationLog.lua")
T.load(POP .. "PNC_PopulationHoomansPolicy.lua")
T.load(POP .. "PNC_PopulationSectorManager.lua")
T.load(POP .. "PNC_PopulationBudget.lua")
T.load(POP .. "PNC_GenerationQueue.lua")
T.load(POP .. "PNC_SettlementCandidateManager.lua")
T.load(POP .. "PNC_StarterPopulation.lua")

PNC.MobileGroupDirector = {}
function PNC.MobileGroupDirector.GenerateForFaction(factionID, spec)
    lastMobileSpec = PNC.Core.DeepCopy(spec)
    local faction = factions[factionID]
    faction.mobile = { active = true, site = PNC.Core.DeepCopy(spec.siteSpec) }
    for index = 1, spec.groupSize do
        npcSerial = npcSerial + 1
        local id = spec.actorIDs and spec.actorIDs[index]
            or ("npc_population_" .. npcSerial)
        PNC.Registry.Data[id] = { id = id, alive = true,
            presenceState = "abstract", x = spec.siteSpec.home.x,
            y = spec.siteSpec.home.y, z = spec.siteSpec.home.z,
            health = { current = 100, max = 100 },
            affiliation = { role = index == 1 and "leader" or "scavenger" },
            generation = PNC.Core.DeepCopy(spec.generation) }
        faction.memberIDs[id] = true
        if index == 1 then faction.leaderNPCID = id end
    end
    return true, "mobile_group_generated", { createdCount = spec.groupSize }
end

PNC.CommunityDirector = {}
function PNC.CommunityDirector.GenerateForFaction(factionID, spec)
    lastCommunitySpec = PNC.Core.DeepCopy(spec)
    communitySerial = communitySerial + 1
    local id = spec.communityID
        or ("community_population_" .. communitySerial)
    local members = {}
    for index = 1, spec.groupSize do
        npcSerial = npcSerial + 1
        local npcID = spec.actorIDs and spec.actorIDs[index]
            or ("npc_population_" .. npcSerial)
        PNC.Registry.Data[npcID] = { id = npcID, alive = true,
            presenceState = "abstract", generation = PNC.Core.DeepCopy(spec.generation) }
        factions[factionID].memberIDs[npcID] = true
        members[npcID] = true
    end
    communities[id] = { id = id, factionID = factionID, status = "active",
        mode = "settled", home = PNC.Core.DeepCopy(spec.siteSpec.home),
        siteID = spec.siteSpec.id, site = PNC.Core.DeepCopy(spec.siteSpec),
        memberIDs = members }
    return true, "group_generated", { communityID = id,
        createdCount = spec.groupSize }
end

PNC.CoreSurvivorWorldAdapter = {
    CanCommitGeneratedPlans = function() return true end,
    CommitGeneratedCommunityPlan = function(plan)
        local okF, _, fac = PNC.Factions.Create({
            id = plan.factionID,
            name = plan.factionName or plan.communityName or "Settlers",
            archetypeID = plan.factionArchetypeID or "settler",
            tags = { settlement = true, populationGenerated = true },
        })
        if not okF or not fac then return nil, "faction_failed" end
        local gen = {
            source = plan.source,
            generationID = plan.generationID,
            sectorID = plan.sectorID,
            seed = plan.seed,
        }
        local loc = PNC.AbstractLocations.Get(plan.locationID)
        local siteID = plan.siteID
            or (loc and (loc.siteID or loc.sourceSiteID or (loc.site and loc.site.id)))
            or string.gsub(tostring(plan.locationID or ""), "^aloc_", "")
        local okC, reason, res = PNC.CommunityDirector.GenerateForFaction(fac.id, {
            communityID = plan.communityID,
            groupSize = #(plan.memberActorIDs or {}) > 0 and #plan.memberActorIDs
                or (tonumber(plan.initialPopulation) or 4),
            actorIDs = plan.memberActorIDs,
            siteSpec = plan.siteSpec or plan.site or {
                id = siteID,
                home = plan.home or (loc and { x = loc.x, y = loc.y, z = loc.z or 0 })
                    or { x = 0, y = 0, z = 0 },
            },
            generation = gen,
            presenceMode = "auto",
            allowLive = true,
        })
        if not okC then return nil, reason or "community_failed" end
        if communities[res.communityID] then
            communities[res.communityID].generation = PNC.Core.DeepCopy(gen)
        end
        return PNC.Communities.Get(res.communityID), "committed"
    end,
    CommitGeneratedGroupPlan = function(plan)
        local okF, _, fac = PNC.Factions.Create({
            id = plan.factionID,
            name = plan.factionName or "Roamers",
            archetypeID = plan.factionArchetypeID or "refugee",
            tags = { mobileGroup = true, populationGenerated = true },
        })
        if not okF or not fac then return nil, "faction_failed" end
        local loc = PNC.AbstractLocations.Get(plan.locationID)
        local home = plan.home or (loc and { x = loc.x, y = loc.y, z = loc.z or 0 })
            or { x = 0, y = 0, z = 0 }
        local groupSize = #(plan.memberActorIDs or {}) > 0 and #plan.memberActorIDs
            or (tonumber(plan.memberCount) or 3)
        local gen = {
            source = plan.source,
            generationID = plan.generationID,
            sectorID = plan.sectorID,
            seed = plan.seed,
        }
        local okM, reason = PNC.MobileGroupDirector.GenerateForFaction(fac.id, {
            groupSize = groupSize,
            actorIDs = plan.memberActorIDs,
            siteSpec = { id = plan.locationID, home = home },
            generation = gen,
            presenceMode = "auto",
            allowLive = true,
        })
        if not okM then return nil, reason or "group_failed" end
        local grp = PNC.AbstractGroups.ImportMobileFaction(fac.id, {
            groupID = plan.groupID,
            groupType = plan.groupType,
            locationID = plan.locationID,
        })
        if not grp then return nil, "group_import_failed" end
        grp.generation = PNC.Core.DeepCopy(gen)
        return grp, "committed"
    end,
}
PNC.API = { Despawn = function(id) PNC.Registry.Data[id] = nil return true end }
T.load(POP .. "PNC_GroupGenerator.lua")
T.load(POP .. "PNC_SettlementGenerator.lua")
T.load(POP .. "PNC_CommunityGroupFormation.lua")
T.load(POP .. "PNC_PopulationReconciler.lua")
T.load(POP .. "PNC_PopulationDirector.lua")

PNC.HoomansWorldView.Load()
players = { { getX = function() return 0 end, getY = function() return 0 end,
    getZ = function() return 0 end } }
PNC.PopulationSectors.RefreshPlayers()
local sectorID = PNC.PopulationSectors.IDForPosition(0, 0)
local sector = PNC.PopulationSectors.Get(sectorID)
T.equal(PNC.PopulationSectors.ListRelevant()[1].id, sectorID,
    "active sector receives reconciliation priority")
local resolved = PNC.PopulationSandbox.Resolve()
local onePlayer = { worldAge = worldHour, resolved = resolved,
    playerCount = 1, activeSectorCount = 1 }
local normal = PNC.PopulationBudget.Calculate(sector, onePlayer)
T.equal(normal.groups.desired, 5, "normal group target")
T.equal(normal.settlements.desired, 1, "normal settlement target")

ArrayList = { new = function()
    local value = { items = {} }
    function value:add(item) self.items[#self.items + 1] = item end
    function value:size() return #self.items end
    function value:get(index) return self.items[index + 1] end
    return value
end }
local starterDefinition = {
    -- A building in the outer relevant footprint exercises the bootstrap's
    -- anti-pop-in-aware sector ordering.
    getX = function() return 1580 end,
    getY = function() return 1380 end,
    getX2 = function() return 1621 end,
    getY2 = function() return 1421 end,
    containsRoom = function(_, name)
        return name == "bedroom" or name == "kitchen"
    end,
}
local metaDefinitions = { starterDefinition }
function getWorld()
    return { getMetaGrid = function()
        return { getBuildingsIntersecting = function(_, minX, minY, maxX, maxY,
            output)
            for _, definition in ipairs(metaDefinitions) do
                local x, y = definition:getX(), definition:getY()
                if x >= minX and x <= maxX and y >= minY and y <= maxY then
                    output:add(definition)
                end
            end
        end }
    end }
end
PNC.CommunitySiteResolver = {
    IsResidentialDefinition = function() return true end,
    DescribeBuildingDefinition = function(definition, z)
        local minX, minY = definition:getX(), definition:getY()
        local maxX, maxY = definition:getX2() - 1, definition:getY2() - 1
        local site = { kind = "building", home = {
            x = (minX + maxX) / 2, y = (minY + maxY) / 2,
            z = z, radius = 12 }, bounds = { minX = minX, minY = minY,
            maxX = maxX, maxY = maxY, minZ = z, maxZ = z } }
        site.id = PNC.Communities.BuildSiteID(site)
        return site
    end,
}
local populationSeed, engineSeed = PNC.PopulationSectors.WorldSeed()
T.truthy(populationSeed > 0, "population seed resolves")
T.equal(engineSeed, "PNC-TEST-WORLD-SEED", "engine world seed retained")
local starterQueued, starterReason, starterDebug = PNC.StarterPopulation.Run(
    worldHour)
T.truthy(starterQueued, "starter settlement queues on an empty world: "
    .. tostring(starterReason) .. "/" .. tostring(starterDebug
        and starterDebug.discovered) .. "/" .. tostring(starterDebug
        and starterDebug.diagnostics and starterDebug.diagnostics[1]
        and starterDebug.diagnostics[1].reason))
T.equal(starterReason, "queued", "starter queue reason")
T.truthy(starterDebug.discovered > 0, "bounded meta discovery finds starter site")
T.equal(PNC.GenerationQueue.Snapshot(worldHour)[1].source,
    "WORLD_POPULATION_BOOTSTRAP", "starter queue provenance")
T.equal(PNC.GenerationQueue.Count("GROUP"), 1,
    "starter package queues one seeded roaming group")
PNC.GenerationQueue.Clear()
local groupFallbackDefinition = {
    getX = function() return -820 end,
    getY = function() return 1380 end,
    getX2 = function() return -779 end,
    getY2 = function() return 1421 end,
    containsRoom = starterDefinition.containsRoom,
}
metaDefinitions[#metaDefinitions + 1] = groupFallbackDefinition
local groupFallbackSector = PNC.PopulationSectors.IDForPosition(
    groupFallbackDefinition:getX(), groupFallbackDefinition:getY())
local fallbackGroupPlan, fallbackGroupReason = PNC.GroupGenerator.BuildPlan({
    sectorId = groupFallbackSector,
    source = "WORLD_POPULATION_DIRECTOR",
}, onePlayer)
T.truthy(fallbackGroupPlan ~= nil,
    "roaming group uses bounded meta fallback: " .. tostring(fallbackGroupReason))
T.equal(PNC.PopulationSectors.IDForPosition(
    PNC.AbstractLocations.Get(fallbackGroupPlan.locationID).x,
    PNC.AbstractLocations.Get(fallbackGroupPlan.locationID).y),
    groupFallbackSector, "fallback group site belongs to sector")
T.equal(PNC.SettlementCandidates.LastMetaDiscovery[groupFallbackSector].purpose,
    "GROUP_FALLBACK", "group fallback discovery is diagnosed")
local sawMetaTrace = false
for _, line in ipairs(directorLogLines) do
    if string.find(line, "event=META_SITE_DISCOVERY", 1, true)
        and string.find(line, "purpose=GROUP_FALLBACK", 1, true)
    then sawMetaTrace = true break end
end
T.truthy(sawMetaTrace, "bounded group discovery writes a structured trace")

PNC.GenerationQueue.Clear()
PNC.PopulationDirector.StartupGraceUntil = worldHour + 1
local startupProcessed = PNC.PopulationDirector.ProcessStarterPopulation(
    worldHour)
T.truthy(startupProcessed >= 2,
    "immediate starter pump commits settlement and roaming group")
T.equal(#PNC.Communities.List(), 1,
    "new world immediately receives one canonical settlement")
T.truthy(#PNC.AbstractGroups.List() >= 1,
    "new world immediately receives a seeded abstract roaming group")
T.truthy(PNC.StarterPopulation.GetDebugSnapshot().completed,
    "starter completion is recorded by the immediate pump")

-- Return to a clean world for the remaining focused transaction tests.
factions, communities = {}, {}
PNC.Registry.Data = {}
PNC.HoomansWorldView.Registry = PNC.AbstractWorldTypes.NewRegistry()
PNC.HoomansWorldView.Loaded = true
PNC.HoomansWorldView.Dirty = false
PNC.AbstractLocations.Cells, PNC.AbstractLocations.Membership = {}, {}
PNC.AbstractLocations.IndexedRevision = -1
PNC.AbstractLocations.RebuildIndex()
PNC.PopulationSectors.Runtime, PNC.PopulationSectors.GroupIDs = {}, {}
PNC.PopulationSectors.CommunityIDs, PNC.PopulationSectors.GroupSector = {}, {}
PNC.PopulationSectors.CommunitySector = {}
PNC.PopulationSectors.PlayerPositions = {}
PNC.SettlementCandidates.Pools = {}
PNC.SettlementCandidates.Reservations = {}
PNC.GenerationQueue.Clear()
PNC.PopulationDirector.Initialized = false
PNC.StarterPopulation.LastRun = nil
PNC.PopulationSectors.RefreshPlayers()
sectorID = PNC.PopulationSectors.IDForPosition(0, 0)
sector = PNC.PopulationSectors.Get(sectorID)
local resetSeed = PNC.PopulationSectors.WorldSeed()
T.equal(resetSeed, populationSeed, "reset retains deterministic engine seed")
T.truthy(PNC.StarterPopulation.Run(worldHour),
    "clean test world can queue its starter package")
PNC.GenerationQueue.Clear()

T.equal(PNC.GroupGenerator.ChooseArchetype(sectorID, worldHour, 4567),
    PNC.GroupGenerator.ChooseArchetype(sectorID, worldHour, 4567),
    "archetype selection is seed deterministic")
local seededGroupTypes, seededSettlementTypes = {}, {}
for seed = 1, 64 do
    seededGroupTypes[PNC.GroupGenerator.ChooseArchetype(
        sectorID, worldHour, seed)] = true
    local _, factionType = PNC.SettlementGenerator.ChooseFaction(seed)
    seededSettlementTypes[factionType] = true
end
local groupTypeCount, settlementTypeCount = 0, 0
for _ in pairs(seededGroupTypes) do groupTypeCount = groupTypeCount + 1 end
for _ in pairs(seededSettlementTypes) do
    settlementTypeCount = settlementTypeCount + 1
end
T.truthy(groupTypeCount > 1, "world seeds vary roaming archetypes")
T.truthy(settlementTypeCount > 1, "world seeds vary settlement archetypes")

for index = 1, normal.groups.lowerThreshold do
    local id = "agroup_hysteresis_" .. index
    PNC.HoomansWorldView.Registry.groupsByID[id] =
        PNC.AbstractWorldTypes.NormalizeGroup({ id = id, groupType = "SCAVENGER",
            memberIds = {}, state = "IDLE", mission = "SCAVENGE",
            location = PNC.AbstractLocations.Ref({ id = "aloc_hysteresis",
                type = "TEMPORARY", x = 10, y = 10, z = 0 }) }, id)
    -- Normalization requires the location record only as a stable reference;
    -- the population index remains the tested source of counts here.
    PNC.PopulationSectors.RegisterGroup(PNC.HoomansWorldView.Registry.groupsByID[id])
end
local healthyBand = PNC.PopulationBudget.Calculate(
    PNC.PopulationSectors.Get(sectorID), onePlayer)
T.equal(healthyBand.groups.deficit, 0, "healthy lower band suppresses generation")
local removedHysteresis = "agroup_hysteresis_" .. normal.groups.lowerThreshold
PNC.HoomansWorldView.Registry.groupsByID[removedHysteresis] = nil
PNC.PopulationSectors.UnregisterGroup(removedHysteresis)
local belowBand = PNC.PopulationBudget.Calculate(
    PNC.PopulationSectors.Get(sectorID), onePlayer)
T.truthy(belowBand.groups.deficit > 0, "below healthy band generates pressure")
for index = 1, normal.groups.lowerThreshold - 1 do
    local id = "agroup_hysteresis_" .. index
    PNC.HoomansWorldView.Registry.groupsByID[id] = nil
    PNC.PopulationSectors.UnregisterGroup(id)
end

SandboxVars.ProjectHoomans.NPCPopulation = 5
local high = PNC.PopulationBudget.Calculate(sector, {
    worldAge = worldHour, resolved = PNC.PopulationSandbox.Resolve(),
    playerCount = 1, activeSectorCount = 1 })
T.truthy(high.groups.desired > normal.groups.desired, "high target increases")
SandboxVars.ProjectHoomans.NPCPopulation = 1
local disabled = PNC.PopulationBudget.Calculate(sector, {
    worldAge = worldHour, resolved = PNC.PopulationSandbox.Resolve(),
    playerCount = 1, activeSectorCount = 1 })
T.equal(disabled.groups.desired, 0, "disabled group target")
T.equal(disabled.settlements.desired, 0, "disabled settlement target")
SandboxVars.ProjectHoomans.NPCPopulation = 4

local scaleOne = PNC.PopulationBudget.MultiplayerFactor(1, 1, resolved)
local scaleFourTogether = PNC.PopulationBudget.MultiplayerFactor(4, 1, resolved)
local scaleFourSpread = PNC.PopulationBudget.MultiplayerFactor(4, 4, resolved)
T.truthy(scaleFourTogether > scaleOne, "multiplayer grows")
T.truthy(scaleFourTogether < 4, "multiplayer is sublinear")
T.truthy(scaleFourSpread > scaleFourTogether, "spread footprint grows more")

local location = T.truthy(PNC.AbstractLocations.RegisterSite({
    id = "site_population_valid", kind = "building",
    home = { x = 700, y = 100, z = 0, radius = 12 },
    bounds = { minX = 690, minY = 90, maxX = 710, maxY = 110,
        minZ = 0, maxZ = 0 } }, { tags = { HOUSE = true, RURAL = true },
        resourcePotential = { food = 60, water = 60 } }))
PNC.SettlementCandidates.RegisterLocation(location)

local queued = PNC.GenerationQueue.Enqueue("GROUP", { sectorId = sectorID }, worldHour)
T.truthy(queued, "group queued")
local duplicate, duplicateReason = PNC.GenerationQueue.Enqueue("GROUP",
    { sectorId = sectorID }, worldHour)
T.falsy(duplicate, "queue duplicate rejected")
T.equal(duplicateReason, "queue_duplicate", "queue duplicate reason")
PNC.GenerationQueue.Clear()
PNC.GenerationQueue.Enqueue("GROUP", { sectorId = sectorID,
    qualifier = "retry_bound" }, worldHour)
local retryItem = PNC.GenerationQueue.Pop("GROUP", worldHour)
T.truthy(PNC.GenerationQueue.Retry(retryItem, worldHour), "first retry accepted")
retryItem = PNC.GenerationQueue.Pop("GROUP", worldHour)
T.truthy(PNC.GenerationQueue.Retry(retryItem, worldHour), "second retry accepted")
retryItem = PNC.GenerationQueue.Pop("GROUP", worldHour)
local retryAllowed, retryReason = PNC.GenerationQueue.Retry(retryItem, worldHour)
T.falsy(retryAllowed, "retry attempt bound")
T.equal(retryReason, "attempt_limit", "retry bound reason")
PNC.GenerationQueue.Clear()
for index = 1, PNC.DirectorConfig.Population.HARD_MAX_GENERATION_QUEUE + 10 do
    PNC.GenerationQueue.Enqueue("GROUP", { sectorId = sectorID,
        qualifier = tostring(index) }, worldHour)
end
T.equal(PNC.GenerationQueue.Count("GROUP"),
    PNC.DirectorConfig.Population.HARD_MAX_GENERATION_QUEUE,
    "queue hard bound")
PNC.GenerationQueue.Clear()

local oldLooter = PNC.DirectorConfig.Population.GROUP_ARCHETYPE_WEIGHTS.LOOTER
local oldScavenger = PNC.DirectorConfig.Population.GROUP_ARCHETYPE_WEIGHTS.SCAVENGER
local oldShareLooters = SandboxVars.ProjectHoomans.WorldNPCShareLooters
local oldShareScavengers = SandboxVars.ProjectHoomans.WorldNPCShareScavengers
local oldShareRefugees = SandboxVars.ProjectHoomans.WorldNPCShareRefugees
local oldShareTraders = SandboxVars.ProjectHoomans.WorldNPCShareTraders
PNC.DirectorConfig.Population.GROUP_ARCHETYPE_WEIGHTS.LOOTER = 0.80
PNC.DirectorConfig.Population.GROUP_ARCHETYPE_WEIGHTS.SCAVENGER = 0.20
SandboxVars.ProjectHoomans.WorldNPCShareLooters = 0.90
SandboxVars.ProjectHoomans.WorldNPCShareScavengers = 0.05
SandboxVars.ProjectHoomans.WorldNPCShareRefugees = 0.05
SandboxVars.ProjectHoomans.WorldNPCShareTraders = 0.0
T.equal(PNC.GroupGenerator.ChooseArchetype(sectorID, worldHour, 123), "LOOTER",
    "underrepresented weighted archetype wins")
PNC.DirectorConfig.Population.GROUP_ARCHETYPE_WEIGHTS.LOOTER = oldLooter
PNC.DirectorConfig.Population.GROUP_ARCHETYPE_WEIGHTS.SCAVENGER = oldScavenger
SandboxVars.ProjectHoomans.WorldNPCShareLooters = oldShareLooters
SandboxVars.ProjectHoomans.WorldNPCShareScavengers = oldShareScavengers
SandboxVars.ProjectHoomans.WorldNPCShareRefugees = oldShareRefugees
SandboxVars.ProjectHoomans.WorldNPCShareTraders = oldShareTraders

local groupPlan = T.truthy(PNC.GroupGenerator.BuildPlan({ sectorId = sectorID }, onePlayer))
T.truthy(PNC.GroupGenerator.Validate(groupPlan, onePlayer), "group plan validates")
local groupResult = PNC.GroupGenerator.Commit(groupPlan, onePlayer)
T.truthy(groupResult.ok, "group transaction commits")
T.equal(lastMobileSpec.presenceMode, "auto",
    "director mobile group uses canonical auto presence")
T.truthy(lastMobileSpec.allowLive,
    "director mobile group remains eligible for live materialization")
T.truthy(PNC.Factions.Get(groupResult.group.factionId).tags.mobileGroup,
    "director mobile faction receives canonical metadata tags")
T.falsy(string.find(PNC.Factions.Get(groupResult.group.factionId).name,
    "Population ", 1, true) == 1,
    "director mobile faction uses canonical generated naming")
T.truthy(PNC.AbstractGroups.Get(groupResult.group.id) ~= nil,
    "canonical abstract group registered")
T.equal(#groupResult.group.memberIds, groupPlan.memberCount, "canonical NPC membership")
T.equal(groupResult.group.generation.generationID, groupPlan.generationID,
    "group provenance")
local duplicateCommit = PNC.GroupGenerator.Commit(groupPlan, onePlayer)
T.falsy(duplicateCommit.ok, "generation idempotency")
T.equal(duplicateCommit.reason, "GENERATION_ID_DUPLICATE", "idempotency reason")

local nearPlan = PNC.Core.DeepCopy(groupPlan)
nearPlan.generationID = "POP_GROUP_9999999"
nearPlan.locationID = location.id
PNC.PopulationSectors.Ensure(sectorID).groupGenerationCooldownUntil = 0
players = { { getX = function() return 700 end, getY = function() return 100 end,
    getZ = function() return 0 end } }
PNC.PopulationSectors.RefreshPlayers()
local nearValid, nearReason = PNC.GroupGenerator.Validate(nearPlan, onePlayer)
T.falsy(nearValid, "player proximity race rejects")
T.equal(nearReason, "PLAYER_TOO_CLOSE", "player proximity reason")
players = { { getX = function() return 0 end, getY = function() return 0 end,
    getZ = function() return 0 end } }
PNC.PopulationSectors.RefreshPlayers()

local candidate = PNC.SettlementCandidates.Evaluate(location, "settler", resolved, worldHour)
T.truthy(candidate.eligible, "valid settlement candidate")
T.truthy(candidate.score > 0, "candidate score exposed")
local commercialLocation = T.truthy(PNC.AbstractLocations.RegisterSite({
    id = "site_population_commercial", kind = "building",
    home = { x = 700, y = 220, z = 0, radius = 12 },
    bounds = { minX = 690, minY = 210, maxX = 710, maxY = 230,
        minZ = 0, maxZ = 0 } }, { tags = { COMMERCIAL = true },
        resourcePotential = { food = 60, water = 60 } }))
PNC.SettlementCandidates.RegisterLocation(commercialLocation)
local commercialScore = PNC.SettlementCandidates.Evaluate(
    commercialLocation, "settler", resolved, worldHour)
T.truthy(candidate.score > commercialScore.score,
    "faction-preferred rural location scores higher")
PNC.HoomansWorldView.Registry.population.siteHistory[location.id] = {
    formerSettlement = true, destroyedAt = worldHour,
    regenerationBlockedUntil = worldHour + 24 }
local blocked = PNC.SettlementCandidates.Evaluate(location, "settler", resolved, worldHour)
T.falsy(blocked.eligible, "destroyed site blocked")
T.equal(blocked.reason, "DESTROYED_SITE_COOLDOWN", "site cooldown reason")
PNC.HoomansWorldView.Registry.population.siteHistory[location.id] = nil

local racePlan = T.truthy(PNC.SettlementGenerator.BuildPlan(
    { sectorId = sectorID }, onePlayer))
players = { { getX = function() return 700 end, getY = function() return 100 end,
    getZ = function() return 0 end } }
PNC.PopulationSectors.RefreshPlayers()
local communitiesBeforeRace = #PNC.Communities.List()
local raceResult = PNC.SettlementGenerator.Commit(racePlan, onePlayer)
T.falsy(raceResult.ok, "settlement player race rejected")
T.equal(raceResult.reason, "PLAYER_TOO_CLOSE", "settlement race reason")
T.equal(#PNC.Communities.List(), communitiesBeforeRace,
    "failed settlement creates no community")
T.falsy(PNC.SettlementCandidates.HasReservation(
    racePlan.locationID, racePlan.generationID, worldHour),
    "failed settlement releases reservation")
players = { { getX = function() return 0 end, getY = function() return 0 end,
    getZ = function() return 0 end } }
PNC.PopulationSectors.RefreshPlayers()

local settlementPlan = T.truthy(PNC.SettlementGenerator.BuildPlan(
    { sectorId = sectorID }, onePlayer))
T.truthy(PNC.SettlementGenerator.Validate(settlementPlan, onePlayer),
    "settlement plan validates")
local settlementResult = PNC.SettlementGenerator.Commit(settlementPlan, onePlayer)
T.truthy(settlementResult.ok, "settlement transaction commits")
T.equal(lastCommunitySpec.presenceMode, "auto",
    "director settlement uses canonical auto presence")
T.truthy(lastCommunitySpec.allowLive,
    "director settlement remains eligible for live materialization")
T.falsy(string.find(PNC.Factions.Get(settlementResult.community.factionID).name,
    "Population ", 1, true) == 1,
    "director settlement faction uses canonical generated naming")
T.truthy(PNC.Communities.Get(settlementResult.community.id) ~= nil,
    "canonical community registered")
local settlementLocation = PNC.AbstractLocations.Get(settlementPlan.locationID)
T.equal(settlementResult.community.siteID, settlementLocation.sourceSite.id,
    "canonical site reserved")
T.equal(PNC.PopulationSectors.CountSettlements(sectorID), 1,
    "settlement index updated")
local settlementDuplicate = PNC.SettlementGenerator.Commit(settlementPlan, onePlayer)
T.falsy(settlementDuplicate.ok, "settlement idempotency")

local populationConfig = PNC.DirectorConfig.Population
local oldHistoryLimit = populationConfig.GENERATION_HISTORY_LIMIT
local oldHistory = PNC.PopulationSectors.History
local historyProbe = {}
PNC.PopulationSectors.History = historyProbe
populationConfig.GENERATION_HISTORY_LIMIT = 2
for index = 1, 3 do
    local historyCallOK = pcall(PNC.PopulationSectors.AddHistory,
        "RETENTION_TEST_" .. tostring(index), {}, worldHour)
    T.truthy(historyCallOK, "history retention remains callable")
end
T.equal(#historyProbe, 2, "history retention removes oldest entries")
T.equal(historyProbe[1].event, "RETENTION_TEST_2",
    "history retention preserves newest entries")
PNC.PopulationSectors.History = oldHistory
populationConfig.GENERATION_HISTORY_LIMIT = oldHistoryLimit

local populationData = PNC.HoomansWorldView.Registry.population
local oldCommittedLimit = populationConfig.COMMITTED_GENERATION_HISTORY_LIMIT
local oldCommittedIDs = populationData.committedGenerationIds
local oldCommittedOrder = populationData.committedOrder
populationData.committedGenerationIds = {}
populationData.committedOrder = {}
populationConfig.COMMITTED_GENERATION_HISTORY_LIMIT = 2
for index = 1, 3 do
    local committedCallOK = pcall(PNC.PopulationSectors.MarkCommitted,
        "POP_RETENTION_TEST_" .. tostring(index))
    T.truthy(committedCallOK, "committed retention remains callable")
end
T.equal(#populationData.committedOrder, 2,
    "committed retention removes oldest IDs")
T.falsy(populationData.committedGenerationIds["POP_RETENTION_TEST_1"],
    "committed retention drops expired ID")
T.truthy(populationData.committedGenerationIds["POP_RETENTION_TEST_3"],
    "committed retention keeps newest ID")
populationData.committedGenerationIds = oldCommittedIDs
populationData.committedOrder = oldCommittedOrder
populationConfig.COMMITTED_GENERATION_HISTORY_LIMIT = oldCommittedLimit

local closeLocation = T.truthy(PNC.AbstractLocations.RegisterSite({
    id = "site_population_close", kind = "building",
    home = { x = 780, y = 100, z = 0, radius = 10 },
    bounds = { minX = 775, minY = 95, maxX = 785, maxY = 105,
        minZ = 0, maxZ = 0 } }))
local closeCandidate = PNC.SettlementCandidates.Evaluate(
    closeLocation, "settler", resolved, worldHour)
T.falsy(closeCandidate.eligible, "settlement spacing rejects candidate")
T.equal(closeCandidate.reason, "TOO_CLOSE_TO_EXISTING_SETTLEMENT",
    "settlement spacing reason")

local npcCountBeforeParty = 0
for _ in pairs(PNC.Registry.Data) do npcCountBeforeParty = npcCountBeforeParty + 1 end
local oldCommunityMinimum = PNC.DirectorConfig.Population.COMMUNITY_GROUP_MIN_POPULATION
PNC.DirectorConfig.Population.COMMUNITY_GROUP_MIN_POPULATION = 4
local formed, formedReason, party = PNC.CommunityGroupFormation.Try(
    settlementResult.community, worldHour)
T.truthy(formed, "community party formed from reusable members")
T.equal(formedReason, "COMMUNITY_GROUP_CREATED", "community formation reason")
T.equal(party.homeCommunityId, settlementResult.community.id,
    "community party ownership")
T.equal(#party.memberIds, PNC.DirectorConfig.Population.COMMUNITY_GROUP_SIZE,
    "community party reuses bounded membership")
local npcCountAfterParty = 0
for _ in pairs(PNC.Registry.Data) do npcCountAfterParty = npcCountAfterParty + 1 end
T.equal(npcCountAfterParty, npcCountBeforeParty,
    "community group formation creates no NPC records")
PNC.DirectorConfig.Population.COMMUNITY_GROUP_MIN_POPULATION = oldCommunityMinimum

PNC.PopulationDirector.LastResolved = resolved
PNC.PopulationDirector.OnSettlementDestroyed(
    settlementResult.community, "test_destroyed", worldHour)
T.truthy(PNC.PopulationSectors.Ensure(sectorID)
    .settlementGenerationCooldownUntil > worldHour,
    "settlement regeneration cooldown")
T.truthy(PNC.HoomansWorldView.Registry.population.siteHistory[settlementLocation.id]
    .regenerationBlockedUntil > worldHour, "destroyed site history")

local existingGroups = #PNC.AbstractGroups.List()
SandboxVars.ProjectHoomans.NPCPopulation = 1
local lowered = PNC.PopulationBudget.Calculate(PNC.PopulationSectors.Get(sectorID), {
    worldAge = worldHour, resolved = PNC.PopulationSandbox.Resolve(),
    playerCount = 1, activeSectorCount = 1 })
T.equal(lowered.groups.deficit, 0, "lowered population suppresses generation")
T.equal(#PNC.AbstractGroups.List(), existingGroups, "lowered population deletes nothing")
SandboxVars.ProjectHoomans.NPCPopulation = 4

local populationSnapshot = PNC.AbstractWorldTypes.NormalizeRegistry(
    PNC.Core.DeepCopy(PNC.HoomansWorldView.Registry)
)
PNC.HoomansWorldView.Registry = populationSnapshot
PNC.HoomansWorldView.Loaded = true
PNC.HoomansWorldView.Dirty = false
T.truthy(PNC.HoomansWorldView.Registry.population.committedGenerationIds[
    groupPlan.generationID] == true, "committed id survives compatibility snapshot")
T.equal(PNC.HoomansWorldView.Registry.population.worldSeedString,
    "PNC-TEST-WORLD-SEED", "engine world seed string persists")
T.equal(PNC.HoomansWorldView.Registry.population.worldSeed, populationSeed,
    "hashed population seed persists")
T.truthy((PNC.HoomansWorldView.Registry.population.starterAttempts or 0) > 0,
    "starter attempt diagnostics persist")

players = { { getX = function() return 0 end, getY = function() return 0 end,
    getZ = function() return 0 end } }
PNC.Registry.Data.npc_legacy_population = {
    id = "npc_legacy_population", alive = true, presenceState = "abstract",
    generation = { source = "WORLD_POPULATION_DIRECTOR" },
    runtime = { forceAbstract = true }, x = 10, y = 10, z = 0,
}
T.truthy(PNC.PopulationDirector.Initialize(true), "population director initializes")
T.falsy(PNC.Registry.Data.npc_legacy_population.runtime.forceAbstract == true,
    "legacy director NPC is released to normal presence materialization")
T.equal(PNC.PopulationDirector.BootstrapPhase, "WAITING_DRY",
    "bootstrap begins with grace")
PNC.Scheduler.PumpJobs(PNC.PopulationDirector.StartupGraceUntil - 0.01)
T.equal(PNC.PopulationDirector.BootstrapPhase, "WAITING_DRY",
    "startup grace prevents reconciliation")
PNC.Scheduler.PumpJobs(PNC.PopulationDirector.StartupGraceUntil)
T.equal(PNC.PopulationDirector.BootstrapPhase, "WAITING_GENERATION",
    "first post-grace reconciliation is dry")
T.equal(PNC.GenerationQueue.Count("GROUP"), 0,
    "dry bootstrap does not queue groups")
T.equal(PNC.GenerationQueue.Count("SETTLEMENT"), 0,
    "dry bootstrap does not queue settlements")
PNC.Scheduler.PumpJobs(PNC.PopulationDirector.StartupGraceUntil
    + PNC.DirectorConfig.Population.BOOTSTRAP_RECONCILE_DELAY_HOURS)
T.equal(PNC.PopulationDirector.BootstrapPhase, "COMPLETE",
    "live bootstrap follows dry reconciliation")
T.truthy(#PNC.PopulationLog.GetEntries() > 0, "director log keeps entries")
T.truthy(string.find(directorLogLines[1] or "", "%[PopulationDirector%]") ~= nil,
    "director log uses searchable prefix")

local stressStarted = os.clock()
PNC.GenerationQueue.Clear()
PNC.PopulationSectors.RebuildIndexes()
for sectorIndex = 1, 40 do
    local stressSectorID = "psector_" .. tostring(sectorIndex) .. "_10"
    PNC.PopulationSectors.MarkRelevant(stressSectorID, true)
    for groupIndex = 1, 3 do
        local id = "agroup_stress_" .. tostring(sectorIndex) .. "_"
            .. tostring(groupIndex)
        local x, y = sectorIndex * 1000 + groupIndex * 10, 10100
        local group = PNC.AbstractWorldTypes.NormalizeGroup({ id = id,
            groupType = groupIndex == 1 and "LOOTER" or "SCAVENGER",
            memberIds = {}, state = "IDLE", mission = "SCAVENGE",
            location = { id = "aloc_stress_" .. sectorIndex .. "_" .. groupIndex,
                type = "TEMPORARY", x = x, y = y, z = 0 } }, id)
        PNC.HoomansWorldView.Registry.groupsByID[id] = group
        PNC.PopulationSectors.RegisterGroup(group)
    end
end
players = {
    { getX = function() return 1000 end, getY = function() return 10000 end,
        getZ = function() return 0 end },
    { getX = function() return 10000 end, getY = function() return 10000 end,
        getZ = function() return 0 end },
    { getX = function() return 20000 end, getY = function() return 10000 end,
        getZ = function() return 0 end },
    { getX = function() return 40000 end, getY = function() return 10000 end,
        getZ = function() return 0 end },
}
PNC.PopulationSectors.RefreshPlayers()
local stressContext = { worldAge = worldHour, resolved = resolved,
    playerCount = 4, activeSectorCount = 4 }
for _ = 1, 20 do
    PNC.PopulationReconciler.Run("GROUP", worldHour,
        PNC.DirectorConfig.Population.RECONCILE_SECTOR_BUDGET,
        stressContext, false)
end
T.truthy(PNC.GenerationQueue.Count("GROUP")
    <= PNC.DirectorConfig.Population.HARD_MAX_GENERATION_QUEUE,
    "stress queue stays bounded")
T.truthy(PNC.PopulationSectors.Repair(16) <= 16,
    "stress index repair stays budgeted")
T.truthy(os.clock() - stressStarted < 5, "stress accounting remains inexpensive")
T.finish("pnc_population_director_smoke")

T.finish("pnc_population_director_smoke")
