-- Domain test suite: ProjectHoomans unified Core loadout hydration, uninstalled-mod
-- fallback, real clothing thermal protection in physiology, weapon-to-skill synergy,
-- and zero-split-system regression checks.

local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("inventory_equipment.unified_loadout_weather_integration", function()
    T.test("real_clothing_insulation_protects_npc_physiology_against_cold_and_rain", function()
        T.addPackagePaths()
        local CoreWeather = require "PsychopatzCore/Actors/PsychopatzWeatherDressing"
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.WeatherDressing = CoreWeather

        local prevSM = _G.getScriptManager
        local mockClothing = {
            ["Base.Tshirt_DefaultTEXTURE_TINT"] = {
                getBodyLocation = function() return "Tshirt" end,
                getInsulation = function() return 0.12 end,
                getWaterResistance = function() return 0.05 end,
            },
            ["Base.Jacket_Padded"] = {
                getBodyLocation = function() return "Jacket" end,
                getInsulation = function() return 0.95 end,
                getWaterResistance = function() return 0.50 end,
            },
            ["Base.Hat_WinterHat"] = {
                getBodyLocation = function() return "Hat" end,
                getInsulation = function() return 0.85 end,
                getWaterResistance = function() return 0.25 end,
            },
            ["Base.Gloves_LeatherGloves"] = {
                getBodyLocation = function() return "Hands" end,
                getInsulation = function() return 0.70 end,
                getWaterResistance = function() return 0.35 end,
            },
            ["Base.PonchoGreen"] = {
                getBodyLocation = function() return "Jacket" end,
                getInsulation = function() return 0.25 end,
                getWaterResistance = function() return 0.95 end,
            },
        }
        _G.getScriptManager = function()
            return {
                FindItem = function(_, ft) return mockClothing[ft] end,
                getItem = function(_, ft) return mockClothing[ft] end,
            }
        end
        CoreWeather.Reset()

        PNC = {}
        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Core.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_PhysiologyEnv.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Physiology.lua")

        local nakedRec = {
            id = "phys_naked",
            alive = true,
            health = { current = 100, max = 100, state = "normal" },
            equipment = { worn = {} },
            runtime = {},
        }
        local winterRec = {
            id = "phys_winter",
            alive = true,
            health = { current = 100, max = 100, state = "normal" },
            equipment = {
                worn = {
                    Tshirt = "Base.Tshirt_DefaultTEXTURE_TINT",
                    Jacket = "Base.Jacket_Padded",
                    Hat = "Base.Hat_WinterHat",
                    Hands = "Base.Gloves_LeatherGloves",
                },
            },
            runtime = {},
        }
        local rainOverlayRec = {
            id = "phys_rain_overlay",
            alive = true,
            health = { current = 100, max = 100, state = "normal" },
            equipment = { worn = { Tshirt = "Base.Tshirt_DefaultTEXTURE_TINT" } },
            runtime = {
                weatherOverlay = {
                    band = "RAIN",
                    addItems = { { type = "Base.PonchoGreen", wornSlot = "Jacket" } },
                },
            },
        }

        local nakedEnv = PNC.NPCWounds.ResolveEnvironmentExposure(nakedRec, { indoors = false, ambientTempC = -5, rainIntensity = 0 })
        local winterEnv = PNC.NPCWounds.ResolveEnvironmentExposure(winterRec, { indoors = false, ambientTempC = -5, rainIntensity = 0 })
        local rainEnv = PNC.NPCWounds.ResolveEnvironmentExposure(rainOverlayRec, { indoors = false, ambientTempC = 14, rainIntensity = 0.8 })

        T.truthy(winterEnv.clothingInsulation > nakedEnv.clothingInsulation + 0.45,
            "winter clothes provide dramatically higher real insulation than naked")
        T.truthy(rainEnv.clothingWaterRes > nakedEnv.clothingWaterRes + 0.30,
            "active rain poncho weather overlay provides real water resistance")

        -- Step 4 hours in freezing -5C outdoors: naked NPC chills much harder than winter-dressed NPC.
        PNC.NPCWounds.UpdatePhysiology(nakedRec, 4.0, { indoors = false, ambientTempC = -5, rainIntensity = 0 })
        PNC.NPCWounds.UpdatePhysiology(winterRec, 4.0, { indoors = false, ambientTempC = -5, rainIntensity = 0 })
        T.truthy(winterRec.health.body.physiology.coreTempC > nakedRec.health.body.physiology.coreTempC + 0.8,
            "winter clothing mechanically keeps NPC core temperature warmer in sub-zero weather")

        CoreWeather.Reset()
        _G.getScriptManager = prevSM
    end)

    T.test("uninstalled_mod_weapon_hydrates_gracefully_with_melee_fallback", function()
        T.addPackagePaths()
        T.load("tests/support/npc_foundation_fixture.lua")

        local Core = require "PsychopatzCore/Actors/PsychopatzActors"
        local Bridge = PNC.Inventory.ActorInventoryBridge
            or require "PNC/Core/Inventory/PNC_Inventory/Persistence/PNC_Inventory_ActorBridge"

        local prevSM = _G.getScriptManager
        _G.getScriptManager = function()
            return {
                FindItem = function(_, ft)
                    if ft == "RemovedMod.SuperRifle" then return nil end
                    return { getFullType = function() return ft end }
                end,
                getItem = function(_, ft)
                    if ft == "RemovedMod.SuperRifle" then return nil end
                    return { getFullType = function() return ft end }
                end,
            }
        end

        local reg = Core.NewRegistry()
        local actor, err = reg:Create({
            actorId = "npc:uninstalled-mod-test",
            identitySeed = "uninstalled-mod-seed",
            archetypeID = "general",
            starterItems = {
                { fullType = "Base.Tshirt_DefaultTEXTURE_TINT", wornSlot = "Tshirt" },
                { fullType = "RemovedMod.SuperRifle", equippedSlot = "primary" },
                { fullType = "Base.HuntingKnife", key = "tmpl:weapon:reserve" },
            },
        })
        T.truthy(actor, err)

        local record = PNC.Types.NewRecord({
            id = actor.actorId,
            identitySeed = actor.identity.identitySeed,
            archetypeID = "general",
            x = 10, y = 10, z = 0,
        })
        local inv, mode = Bridge.HydrateRecord(record, actor)
        T.truthy(inv, mode)
        T.equal(record.equipment.primaryFullType, "Base.HuntingKnife",
            "missing modded primary weapon safely falls back to reserve melee weapon")
        T.equal(record.weaponMode, "melee", "weaponMode updates to melee after modded gun fallback")

        _G.getScriptManager = prevSM
    end)

    T.test("weapon_to_skill_synergy_matches_equipped_weapon", function()
        T.addPackagePaths()
        PNC = {
            Const = {},
            Core = {
                DeepCopy = function(v) return v end,
                Now = function() return 0 end,
            },
            Identity = {
                Index = function() return 1 end,
                Range = function(_, _, lo, hi) return hi end,
            },
            Archetypes = { Get = function() return nil end },
            Types = { IsColonist = function() return false end },
            SkillCatalog = { GetAllSkillIDs = function() return { "Axe", "LongBlunt", "ShortBlade", "Aiming", "Reloading" } end },
        }
        T.load("ProjectHoomans", "shared", "PNC/Core/Skills/PNC_Skills_Curves.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Skills/PNC_Skills.lua")

        local crowbarNPC = {
            id = "skill_crowbar",
            identitySeed = 101,
            archetypeID = "general",
            tacticalClass = "neutral",
            weaponMode = "melee",
            equipment = { primaryFullType = "Base.Crowbar" },
            runtime = {},
        }
        local knifeNPC = {
            id = "skill_knife",
            identitySeed = 101,
            archetypeID = "general",
            tacticalClass = "neutral",
            weaponMode = "melee",
            equipment = { primaryFullType = "Base.HuntingKnife" },
            runtime = {},
        }
        local rangedNPC = {
            id = "skill_ranged",
            identitySeed = 101,
            archetypeID = "general",
            tacticalClass = "neutral",
            weaponMode = "mixed",
            equipment = { primaryFullType = "Base.Pistol" },
            runtime = {},
        }

        T.truthy(PNC.Skills.GetBaseLevel(crowbarNPC, "LongBlunt") >= 4,
            "crowbar holder specializes in LongBlunt")
        T.truthy(PNC.Skills.GetBaseLevel(knifeNPC, "ShortBlade") >= 4,
            "knife holder specializes in ShortBlade")
        T.truthy(PNC.Skills.GetBaseLevel(rangedNPC, "Aiming") >= 5
            and PNC.Skills.GetBaseLevel(rangedNPC, "Reloading") >= 5,
            "mixed firearm holder receives Aiming and Reloading baseline")
    end)

    T.test("zero_split_legacy_equipment_files_remain", function()
        local retired = {
            T.path("ProjectHoomans", "common_shared", "PNC/EquipmentDefinitions/PNC_EquipmentPools.lua"),
            T.path("ProjectHoomans", "shared", "PNC/Core/Inventory/PNC_Inventory/Equipment/PNC_Inventory_EquipmentPools.lua"),
            T.path("ProjectHoomans", "shared", "PNC/Core/Inventory/PNC_Inventory/Equipment/PNC_Inventory_EquipmentGeneration.lua"),
        }
        for _, path in ipairs(retired) do
            local fh = io.open(path, "r")
            if fh then fh:close() end
            T.falsy(fh, "retired split equipment file must remain deleted: " .. path)
        end
    end)
end)

return T.finish("inventory_equipment.unified_loadout_weather_integration")
