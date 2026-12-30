local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

local function loadPHModules()
    T.addPackagePaths({ "PsychopatzCore", "ProjectHoomans" })
    local CoreScoped = require "PsychopatzCore/WorldEvents/PsychopatzScopedWorldEvents"
    local CoreArchetypes = require "PsychopatzCore/WorldEvents/PsychopatzEventArchetypeRegistry"
    local CoreLifecycle = require "PsychopatzCore/WorldEvents/PsychopatzEventLifecycleEngine"
    local CoreBridge = require "PsychopatzCore/WorldEvents/PsychopatzEventConsequenceBridge"
    local CoreSync = require "PsychopatzCore/WorldEvents/PsychopatzWorldEventsSync"
    local SurvivorWorld = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
    local SpatialEvents = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldEvents"
    local EventMaterializer = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldEventMaterializer"
    local Director = require "PNC/Director/PNC_ScopedWorldEventDirector"
    local Sustainability = require "PNC/Director/Population/PNC_CommunitySustainabilityService"
    local Interaction = require "PNC/Director/Population/PNC_SettlementInteractionService"
    require "PNC/Director/PNC_AbstractAftermathMaterializer"
    return {
        CoreScoped = CoreScoped,
        CoreArchetypes = CoreArchetypes,
        CoreLifecycle = CoreLifecycle,
        CoreBridge = CoreBridge,
        CoreSync = CoreSync,
        SurvivorWorld = SurvivorWorld,
        SpatialEvents = SpatialEvents,
        EventMaterializer = EventMaterializer,
        Director = Director,
        Sustainability = Sustainability,
        Interaction = Interaction,
    }
end

T.suite("abstract_world_travel.unified_world_events_ph", function()
    T.test("PH extends Core archetypes into single registry and modulates actor demeanor via ph.director", function()
        local M = loadPHModules()
        M.CoreScoped.Reset()
        M.CoreBridge.ResetAllCaches()

        local waterDef = M.CoreArchetypes.Get("water_crisis")
        T.truthy(waterDef ~= nil, "water_crisis exists in Core registry")
        T.truthy(waterDef.extensions and waterDef.extensions["ph.director"] ~= nil, "ph.director extension present")
        T.truthy(M.Director.CATALOG.bandit_bonanza ~= nil, "legacy bandit_bonanza resolved through unified Core registry")
        T.truthy(M.Director.CATALOG.water_crisis.demeanor.scarcityAnxiety > 0, "demeanor projected from ph.director")

        local ev = M.CoreLifecycle.Start("water_crisis", {
            scope = "settlement", scopeID = "comm_ph_mood", scopeLabel = "Muldraugh Outpost",
        }, { nowHours = 10, frequencyLevel = 3 })
        T.truthy(ev ~= nil, "water_crisis started")

        local npc = {
            id = "npc_ph_1",
            settlementID = "comm_ph_mood",
            runtime = {},
        }
        local mood = M.Director.ProjectActorDemeanor(npc, 12)
        T.truthy(mood.scarcityAnxiety > 0, "water_crisis raises NPC scarcityAnxiety")
        T.truthy(mood.moraleHope < 0, "water_crisis lowers NPC moraleHope")

        local snap = M.CoreSync.BuildSnapshot({ nowHours = 12, bypassCache = true })
        T.equal(snap.activeCount, 1, "1 active event in unified UI snapshot")
        local foundPHSection = false
        for i = 1, #(snap.active[1].sections or {}) do
            if snap.active[1].sections[i].providerID == "ph.director" then
                foundPHSection = true
            end
        end
        T.truthy(foundPHSection, "ph.director detail section rendered in Unified World Events GUI")
        M.CoreScoped.Reset()
        M.CoreBridge.ResetAllCaches()
    end)

    T.test("scavenger deposit progresses and resolves active food_crisis into relief_recovery", function()
        local M = loadPHModules()
        M.CoreScoped.Reset()
        M.CoreBridge.ResetAllCaches()

        local comm = {
            id = "comm_ph_scav",
            name = "Riverside Depot",
            population = 6,
            home = { x = 6400, y = 5300, z = 0, radius = 12 },
            resources = { food = 10, water = 30, medical = 12, ammo = 12, materials = 12, weapons = 6 },
        }
        local ev = M.CoreLifecycle.Start("food_crisis", {
            scope = "settlement", scopeID = comm.id, entity = comm, scopeLabel = comm.name,
        }, { nowHours = 20, frequencyLevel = 3 })
        T.truthy(ev ~= nil, "food_crisis started")

        local group = {
            id = "grp_scav_1",
            homeCommunityId = comm.id,
            carriedYield = { food = 26, water = 4 },
        }
        local ok, rep = M.Sustainability.DepositScavengerSupplies(group, 24, comm)
        T.truthy(ok and rep ~= nil, "scavenger deposit succeeded")
        T.truthy(M.CoreScoped.Get(ev.eventID) == nil, "food_crisis auto-resolved by scavenger delivery")

        local active = M.CoreScoped.QueryActive({ settlementID = comm.id, includeGlobal = false }, 24)
        T.equal(#active, 1, "follow-up event active")
        T.equal(active[1].eventType, "relief_recovery", "relief_recovery spawned after crisis resolution")
        M.CoreScoped.Reset()
        M.CoreBridge.ResetAllCaches()
    end)

    T.test("grounded bandit_targeting binds real LOOTER group, stages roadblock, clears on NotifySceneCleared, and launches real raid on expiry", function()
        local M = loadPHModules()
        M.CoreScoped.Reset()
        M.CoreBridge.ResetAllCaches()

        local world = M.SurvivorWorld.ActivateRuntime({ worldSeed = 4242 })
        world:UpsertFaction({ id = "fac_rosewood", name = "Rosewood Settlers", archetypeID = "settler" })
        world:UpsertFaction({ id = "fac_raiders", name = "Highway Raiders", archetypeID = "looter" })
        local comm = {
            id = "comm_ph_spatial", factionID = "fac_rosewood", name = "Rosewood Camp",
            population = 6, home = { x = 8100, y = 11500, z = 0, radius = 14 },
            resources = { food = 30, water = 30, medical = 12, ammo = 16, materials = 14, weapons = 8 },
        }
        world:UpsertCommunity(comm)
        world:UpsertGroup({
            id = "grp_hwy_raiders", factionID = "fac_raiders", groupType = "LOOTER",
            location = { x = 8400, y = 11500, z = 0 },
            memberActorIDs = { "hwy_1", "hwy_2", "hwy_3", "hwy_4" },
        })

        local ev = M.CoreLifecycle.Start("bandit_targeting", {
            scope = "settlement", scopeID = comm.id, entity = comm, scopeLabel = comm.name,
        }, { nowHours = 40, frequencyLevel = 3, world = world })
        T.truthy(ev ~= nil, "bandit_targeting started with grounded LOOTER group")
        T.equal(ev.metadata.boundEntityID, "grp_hwy_raiders", "bound to real grp_hwy_raiders")
        T.truthy(world.snapshot.groups["grp_hwy_raiders"].stagingTarget ~= nil, "ph.director staged real group at approach corridor")
        local spID = ev.metadata.spatialEventID
        T.truthy(spID ~= nil and M.SpatialEvents._events[spID] ~= nil, "spatial mirror active")
        T.truthy(M.EventMaterializer.Handlers["BANDIT_ROADBLOCK"] ~= nil, "BANDIT_ROADBLOCK materializer registered")

        local resolvedEv, outcome = M.Director.NotifySceneCleared(spID, { kind = "player", username = "Rick" }, 44)
        T.truthy(resolvedEv ~= nil, "NotifySceneCleared accepted spatialEventID")
        T.equal(outcome, "resolved_success", "resolved_success outcome")
        T.truthy(M.CoreScoped.Get(ev.eventID) == nil, "scoped event removed")
        T.truthy(M.SpatialEvents._events[spID] == nil, "spatial mirror cleaned up")

        -- Unresolved bandit_targeting expiry dispatches real bound raid -> triggers post_raid_strain!
        M.CoreScoped.Reset()
        M.CoreBridge.ResetAllCaches()
        local ev2 = M.CoreLifecycle.Start("bandit_targeting", {
            scope = "settlement", scopeID = comm.id, entity = comm, scopeLabel = comm.name,
        }, { nowHours = 100, frequencyLevel = 3, world = world, ignoreCooldown = true })
        T.truthy(ev2 ~= nil, "second bandit_targeting started")
        M.CoreLifecycle.Resolve(ev2.eventID, "expired", { nowHours = 155, entity = comm, world = world })
        local afterExpire = M.CoreScoped.QueryActive({ settlementID = comm.id, includeGlobal = false }, 155)
        local sawRaidStrain = false
        for i = 1, #afterExpire do
            if afterExpire[i].eventType == "post_raid_strain" then sawRaidStrain = true end
        end
        T.truthy(sawRaidStrain, "unresolved bandit_targeting launched real bound raid and triggered post_raid_strain")

        -- Zero-boilerplate template event (ammo_crisis, NO ph.director extension) still modulates NPC demeanor
        local ammoEv = M.CoreLifecycle.Start("ammo_crisis", {
            scope = "settlement", scopeID = "comm_ammo_auto", scopeLabel = "Outpost Alpha",
        }, { nowHours = 200, frequencyLevel = 3 })
        T.truthy(ammoEv ~= nil, "ammo_crisis started")
        local npc = { id = "npc_auto_mood", settlementID = "comm_ammo_auto", runtime = {} }
        local autoMood = M.Director.ProjectActorDemeanor(npc, 202)
        T.truthy(autoMood.scarcityAnxiety > 0, "auto-inferred demeanor works without explicit ph.director extension")

        M.CoreScoped.Reset()
        M.CoreBridge.ResetAllCaches()
    end)

    T.test("settlement raid outcome organically triggers post_raid_strain on NPC settlements while exempting player bases", function()
        local M = loadPHModules()
        M.CoreScoped.Reset()
        M.CoreBridge.ResetAllCaches()

        local npcComm = {
            id = "comm_ph_raid_npc",
            name = "Echo Creek Mill",
            factionId = "fac_settlers",
            population = 6,
            home = { x = 3500, y = 10900, z = 0, radius = 12 },
            resources = { food = 30, water = 30, medical = 12, ammo = 16, materials = 14, weapons = 8 },
        }
        local playerBase = {
            id = "comm_ph_raid_player",
            name = "Player Compound",
            owner = "player",
            isPlayerBase = true,
            factionId = "fac_player",
            population = 4,
            home = { x = 4000, y = 11000, z = 0, radius = 12 },
            resources = { food = 30, water = 30, medical = 12, ammo = 16, materials = 14, weapons = 8 },
        }
        local raiders = {
            id = "grp_looters_1",
            groupType = "LOOTER",
            factionId = "fac_bandits",
            memberIds = { "b1", "b2", "b3", "b4" },
            resources = { food = 5, water = 5, medical = 2, ammo = 14, materials = 2, weapons = 6 },
        }
        local okNpc, repNpc = M.Interaction.OnGroupArriveAtSettlement(raiders, {
            type = "SETTLEMENT", communityId = npcComm.id, community = npcComm, x = 3500, y = 10900,
        }, 120)
        T.truthy(okNpc and repNpc ~= nil, "NPC raid resolved")
        local npcEvents = M.CoreScoped.QueryActive({ settlementID = npcComm.id, includeGlobal = false }, 120)
        local sawStrain = false
        for i = 1, #npcEvents do
            if npcEvents[i].eventType == "post_raid_strain" then sawStrain = true end
        end
        T.truthy(sawStrain, "NPC raid triggered post_raid_strain")

        local okPlayer, repPlayer = M.Interaction.OnGroupArriveAtSettlement(raiders, {
            type = "SETTLEMENT", communityId = playerBase.id, community = playerBase, x = 4000, y = 11000,
        }, 125)
        T.truthy(okPlayer and repPlayer.outcome == "PLAYER_BASE_PERIMETER_WARNING", "player base gets perimeter warning")
        local pEvents = M.CoreScoped.QueryActive({ settlementID = playerBase.id, includeGlobal = false }, 125)
        T.equal(#pEvents, 0, "player base strictly exempt from post_raid_strain")

        M.CoreScoped.Reset()
        M.CoreBridge.ResetAllCaches()
    end)
end)

T.finish()
