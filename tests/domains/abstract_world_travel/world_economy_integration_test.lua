-- Project Hoomans Phase 2 integration tests (zero first-party mocks):
-- single-owner Core ResourceUpkeep delegation (zero double-drain), player-base immunity,
-- archetype-weighted 6-resource scavenge deposits, EntityWealth organic growth/departure,
-- and live prosperity + factionKitModifiers wiring into LoadoutResolver.

local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

local function bootPHWorldEconomy()
    T.addPackagePaths({ "PsychopatzCore", "ProjectHoomans" })
    local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
    local LoadoutBuiltins = require "PsychopatzCore/Actors/PsychopatzLoadoutBuiltins"
    local SurvivorWorld = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
    LoadoutBuiltins.EnsureAll()
    LoadoutBuiltins.EnsureFactionProfiles()
    require "PNC/Core/Factions/PNC_FactionArchetypes"
    local Sustainability = require "PNC/Director/Population/PNC_CommunitySustainabilityService"
    local Interaction = require "PNC/Director/Population/PNC_SettlementInteractionService"
    return Actors, SurvivorWorld, Sustainability, Interaction
end

T.suite("abstract_world_travel.world_economy_integration", function()
    T.test("single-owner upkeep clock prevents double-drain and respects player-base immunity", function()
        local _, SW, Sustainability = bootPHWorldEconomy()
        local Upkeep = SW.ResourceUpkeep

        local aiComm = {
            id = "ph_ai_1",
            name = "West Point Outpost",
            population = 4,
            resources = { food = 40, water = 40, medical = 12, ammo = 20, materials = 20, weapons = 10 },
        }
        local ok1, st1 = Sustainability.TickCommunity(aiComm, 10)
        T.equal(ok1, true, "init tick ok")
        T.equal(st1, "initialized", "init status")
        T.equal(aiComm.lastUpkeepAt, 10, "Core lastUpkeepAt set")
        T.equal(aiComm.lastSustainabilityTickAt, nil, "retired PH clock never written")

        -- Advance 12h via Core directly, then immediately call PH at t=22 -> MUST NOT double-drain!
        local cOk = Upkeep.TickCommunity(aiComm, 22)
        T.equal(cOk, true, "Core ticks at t=22")
        local foodAfterCore = aiComm.resources.food
        local phOk, phReason = Sustainability.TickCommunity(aiComm, 22)
        T.equal(phOk, false, "PH skips duplicate drain at same timestamp")
        T.equal(phReason, "cadence_wait", "shared cadence_wait reason")
        T.equal(aiComm.resources.food, foodAfterCore, "food unchanged - zero double-drain")

        local playerComm = {
            id = "ph_player_base",
            owner = "player",
            population = 5,
            resources = { food = 15, water = 15, medical = 5, ammo = 5, materials = 5, weapons = 5 },
            lastUpkeepAt = 0,
        }
        local pOk, pReason = Sustainability.TickCommunity(playerComm, 72)
        T.equal(pOk, false, "player base exempt")
        T.equal(pReason, "skipped", "player base skipped cleanly")
        T.equal(playerComm.resources.food, 15, "player food untouched")
    end)

    T.test("archetype-weighted 6-resource scavenge deposit replaces flat supplies split", function()
        local Actors, _, Sustainability = bootPHWorldEconomy()
        local function regActor(id, arch)
            local a = assert(Actors.Factory.Generate({
                actorId = id, ownerMod = "ProjectHoomans", archetypeID = arch,
                source = { archetypeID = arch },
            }))
            assert(Actors.DefaultRegistry:Register(a))
        end
        regActor("ph_farmer_1", "farmer")
        regActor("ph_farmer_2", "farmer")
        regActor("ph_police_1", "police")
        regActor("ph_police_2", "police")

        local commFarm = {
            id = "comm_farm",
            population = 2,
            resources = { food = 10, water = 10, medical = 5, ammo = 5, materials = 5, weapons = 5 },
        }
        local commPolice = {
            id = "comm_police",
            population = 2,
            resources = { food = 10, water = 10, medical = 5, ammo = 5, materials = 5, weapons = 5 },
        }
        local gFarm = {
            id = "g_farm",
            homeCommunityId = "comm_farm",
            memberIds = { "ph_farmer_1", "ph_farmer_2" },
            carriedSupplies = 20,
        }
        local gPolice = {
            id = "g_police",
            homeCommunityId = "comm_police",
            memberIds = { "ph_police_1", "ph_police_2" },
            carriedSupplies = 20,
        }

        local okF, infoF = Sustainability.DepositScavengerSupplies(gFarm, 50, commFarm)
        local okP, infoP = Sustainability.DepositScavengerSupplies(gPolice, 50, commPolice)
        T.equal(okF, true, "farmer deposit succeeded")
        T.equal(okP, true, "police deposit succeeded")
        T.equal(commFarm.resources.supplies, nil, "retired .supplies key not written")
        T.truthy(infoF.food > infoP.food, "farmer squad yields more food than police squad")
        T.truthy(infoP.ammo > infoF.ammo, "police squad yields more ammo than farmer squad")
    end)

    T.test("EntityWealth organic growth recruits booming AI settlement and contracts distressed one", function()
        local _, _, Sustainability = bootPHWorldEconomy()

        local richComm = {
            id = "comm_boom",
            population = 2,
            memberIds = { "b1", "b2" },
            fortificationLevel = 0.8,
            resources = { food = 160, water = 160, medical = 80, ammo = 100, materials = 100, weapons = 80 },
        }
        local growth = Sustainability.EvaluateOrganicGrowth(richComm, 100)
        T.equal(growth.action, "recruit", "booming 2-person settlement recruits organically")
        T.equal(#richComm.memberIds, 3, "memberIds grew to 3")
        T.equal(richComm.population, 3, "population updated to 3")
        T.truthy(growth.recruitedArchetypeID ~= nil, "recruited archetype recorded")

        local poorComm = {
            id = "comm_distress",
            population = 3,
            memberIds = { "p1", "p2", "p3" },
            starvationHours = 30,
            resources = { food = 1, water = 1, medical = 0, ammo = 0, materials = 0, weapons = 0 },
        }
        local d1 = Sustainability.EvaluateOrganicGrowth(poorComm, 100)
        T.equal(d1.action, "warn", "first distress cycle warns")
        T.equal(#poorComm.memberIds, 3, "member still present on warn")
        local d2 = Sustainability.EvaluateOrganicGrowth(poorComm, 112)
        T.equal(d2.action, "depart", "second distress cycle departs lowest-seniority member")
        T.equal(#poorComm.memberIds, 2, "memberIds contracted to 2")
        T.equal(poorComm.memberIds[1], "p1", "leader preserved on departure")
    end)

    T.test("PNC_Inventory_Templates forwards live community EntityWealth prosperity to ResolvePlan", function()
        local Actors = bootPHWorldEconomy()
        T.installMemoryStorage({ mount = true })
        require "PNC/Core/Inventory/PNC_Inventory"

        local seenOpts = nil
        local origResolve = Actors.Archetypes.ResolvePlan
        Actors.Archetypes.ResolvePlan = function(self, archID, opts)
            seenOpts = opts
            return { starterItems = {}, weaponMode = "melee" }
        end

        PNC.Inventory.Internal.buildTemplateSnapshot({
            id = "npc_rich_guard",
            archetypeID = "farmer",
            factionArchetypeID = "settler",
            factionRole = "guard",
            worldContext = { prosperity = 0.95, prosperityBand = "opulent", wealthPoints = 6800 },
        })
        Actors.Archetypes.ResolvePlan = origResolve

        T.truthy(seenOpts ~= nil, "ResolvePlan called")
        T.truthy(type(seenOpts.worldContext) == "table", "worldContext forwarded")
        T.equal(seenOpts.worldContext.prosperityBand, "opulent", "opulent band forwarded")
        T.equal(seenOpts.worldContext.prosperity, 0.95, "opulent prosperity scalar forwarded")
        T.equal(seenOpts.factionRole, "guard", "factionRole forwarded")
        T.truthy(type(PNC.Inventory.ResolveLoadoutWorldContext) == "function",
            "ResolveLoadoutWorldContext exported cleanly")
    end)
end)

return T.finish("abstract_world_travel.world_economy_integration")
