-- Starting Companion dual-budget system (Build Points + MarketSense Gear $),
-- 8 new negative NPC traits + engine hooks, vanilla trait lookup fix,
-- budget-aware rerolls, Auto-Fit, and server-side validation parity.
-- @allow-fault-injection: isolated server customization service unit seam
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

local function loadCoreTraitStack()
    T.addPackagePaths()
    PNC = { Core = { Now = function() return 1000 end, Clamp = function(v, lo, hi) return math.max(lo, math.min(hi, v)) end } }
    SandboxVars = { ProjectHoomans = {} }
    T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Constants.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Sandbox.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Identity/PNC_Identity.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Skills/PNC_SkillCatalog.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Skills/PNC_Skills_Curves.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Needs/PNC_PlayerNeedsModel.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Traits/PNC_NPCTraitRegistry.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Traits/PNC_NPCTraitDefinitions.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Traits/PNC_NPCTraitEffects.lua")
    return require("PNC/Core/Companions/PNC_StartingCompanionBudget")
end

T.suite("companion_orders.starting_companion_budget_and_traits", function()
    T.test("dual_pool_skill_curve_trait_costs_and_caps", function()
        local Budget = loadCoreTraitStack()
        Budget.ResetPriceCache()

        -- Progressive skill cost curve: Lv1=1, Lv2=2, Lv3=4, Lv4=6, Lv5=9, Lv6=12
        T.equal(Budget.GetSkillCost("Aiming", 0, 0), 0, "lv0 costs 0")
        T.equal(Budget.GetSkillCost("Aiming", 1, 0), 1, "lv1 costs 1")
        T.equal(Budget.GetSkillCost("Aiming", 2, 0), 2, "lv2 costs 2")
        T.equal(Budget.GetSkillCost("Aiming", 3, 0), 4, "lv3 costs 4")
        T.equal(Budget.GetSkillCost("Aiming", 4, 0), 6, "lv4 costs 6")
        T.equal(Budget.GetSkillCost("Aiming", 5, 0), 9, "lv5 costs 9")
        T.equal(Budget.GetSkillCost("Aiming", 6, 0), 12, "lv6 costs 12")
        T.equal(Budget.GetSkillCost("Aiming", 4, 2), 4, "baseline Lv2 -> Lv4 only charges Lv3+Lv4")

        -- Verify all 8 new negative NPC traits exist with negative (refund) costs
        local expectedNewNeg = {
            pnc_hemophiliac = -4,
            pnc_slow_healer = -3,
            pnc_bad_back = -4,
            pnc_glass_jaw = -4,
            pnc_shaky_hands = -3,
            pnc_slacker = -3,
            pnc_abrasive = -2,
            pnc_gloom_prone = -3,
        }
        for id, expectedCost in pairs(expectedNewNeg) do
            local def = PNC.NPCTraits.GetDefinition(id)
            T.truthy(def, "new negative trait registered: " .. id)
            T.equal(Budget.GetNPCTraitCost(id), expectedCost, "cost matches for " .. id)
        end

        -- Negative trait refund caps cleanly at maxNegTraitPoints (+8 default)
        local evalCap = Budget.EvaluateBlueprint({
            archetypeID = "general",
            skillLevels = { Aiming = 4 }, -- 6 pts
            npcTraits = { "pnc_veteran", "pnc_hemophiliac", "pnc_bad_back", "pnc_delicate" }, -- +5 pos, 12 neg -> capped to 8
            vanillaTraits = {},
            startingItems = {},
        })
        T.equal(evalCap.rawNegativeRefund, 12, "raw negative refund tracked")
        T.equal(evalCap.cappedNegativeRefund, 8, "negative refund capped at sandbox limit")
        T.truthy(evalCap.negativeRefundCapped, "cap flag set")
        T.equal(evalCap.pointsBudget, 16, "8 base + 8 capped neg = 16 pts")
        T.equal(evalCap.pointsSpent, 11, "6 skill + 5 veteran = 11 pts")
        T.equal(evalCap.pointsRemaining, 5, "5 pts left")
        T.truthy(evalCap.valid, "within budget and caps")

        -- Mutually exclusive NPC traits (pnc_veteran + pnc_glass_jaw) are rejected
        local evalConflict = Budget.EvaluateBlueprint({
            archetypeID = "general",
            npcTraits = { "pnc_veteran", "pnc_glass_jaw" },
        })
        T.falsy(evalConflict.valid, "conflicting NPC traits rejected")
        T.equal(evalConflict.errors[1].code, "trait_conflict", "conflict error code reported")

        -- Skill cap violation & unsupported vanilla trait rejection
        local evalBad = Budget.EvaluateBlueprint({
            archetypeID = "general",
            skillLevels = { Aiming = 8 },
            vanillaTraits = { "Illiterate" },
        })
        T.falsy(evalBad.valid, "over skill cap and unsupported vanilla trait rejected")
        T.equal(#evalBad.skillViolations, 1, "skill cap violation recorded")
        T.equal(evalBad.unsupportedVanilla[1], "Illiterate", "Illiterate rejected as non-simulated")

        -- Unlimited sandbox mode bypasses all caps cleanly
        SandboxVars.ProjectHoomans.StartingCompanionBudgetMode = 2
        local evalFree = Budget.EvaluateBlueprint({
            archetypeID = "general",
            skillLevels = { Aiming = 10, LongBlade = 10 },
            npcTraits = { "pnc_veteran", "pnc_hardy", "pnc_ironnerves" },
            startingItems = { { type = "Base.Shotgun", stack = 5 } },
        })
        T.falsy(evalFree.enabled, "unlimited mode disables enforcement")
        T.truthy(evalFree.valid, "unlimited mode allows any build")
    end)

    T.test("marketsense_gear_budget_cosmetic_free_blacklist_and_unspent_cash", function()
        local Budget = loadCoreTraitStack()
        local pricingRev = 1
        local blacklisted = { ["Mod.OPMinigun"] = true }
        local priceTable = {
            ["Base.Tshirt_DefaultTEXTURE"] = { price = 18, category = "Clothing" },
            ["Base.Trousers_Denim"] = { price = 25, category = "Clothing" },
            ["Base.BaseballBat"] = { price = 80, category = "Weapon" },
            ["Base.Bag_DuffelBag"] = { price = 95, category = "Container" },
            ["Base.Vest_BulletCivilian"] = { price = 140, category = "Clothing" },
            ["Base.Bandage"] = { price = 15, category = "Medical" },
            ["Mod.OPMinigun"] = { price = 500, category = "Weapon" },
        }
        MarketSense = {
            GetPricingRevision = function() return pricingRev end,
            GetPriceDetails = function(fullType) return priceTable[fullType] end,
            GetPrice = function(fullType) return priceTable[fullType] and priceTable[fullType].price or 0 end,
            IsItemBlacklisted = function(fullType) return blacklisted[fullType] == true end,
        }
        Budget.ResetPriceCache()

        -- Ordinary cosmetic clothing is $0; protective vest, bags, weapons, meds use MarketSense $
        local tshirt = Budget.GetItemPricing("Base.Tshirt_DefaultTEXTURE")
        T.truthy(tshirt.cosmeticFree, "t-shirt is cosmetic free")
        T.equal(tshirt.price, 0, "t-shirt costs $0")

        local vest = Budget.GetItemPricing("Base.Vest_BulletCivilian")
        T.falsy(vest.cosmeticFree, "bulletproof vest is functional armor")
        T.equal(vest.price, 140, "bulletproof vest uses MarketSense price")

        local bat = Budget.GetItemPricing("Base.BaseballBat")
        T.equal(bat.price, 80, "weapon uses MarketSense price")

        -- Shared party gear fund across 2 companions ($250 x 2 = $500)
        SandboxVars.ProjectHoomans.StartingCompanionGearBudget = 250
        SandboxVars.ProjectHoomans.StartingCompanionSharedGearBudget = true
        SandboxVars.ProjectHoomans.StartingCompanionKeepUnspentCash = true
        local roster = Budget.EvaluateRoster({
            PNC_HasBrother = {
                fields = {
                    appearance = { slots = {
                        Tshirt = { mode = "item", type = "Base.Tshirt_DefaultTEXTURE" },
                        TorsoExtraVest = { mode = "item", type = "Base.Vest_BulletCivilian" }, -- $140
                    } },
                    startingItems = {
                        { type = "Base.BaseballBat", stack = 1 }, -- $80
                        { type = "Base.Bag_DuffelBag", stack = 1 }, -- $95
                    },
                },
            }, -- brother spends $315 (> $250 individual, valid under $500 shared)
            PNC_HasSister = {
                fields = {
                    startingItems = {
                        { type = "Base.Bandage", stack = 2 }, -- $30
                    },
                },
            },
        }, { "PNC_HasBrother", "PNC_HasSister" })
        T.truthy(roster.valid, "shared party fund allows unequal split across companions")
        T.equal(roster.partyGearBudget, 500, "2 companions x $250 = $500")
        T.equal(roster.partyGearSpent, 345, "$315 + $30 = $345")
        T.equal(roster.partyGearRemaining, 155, "$155 remaining")
        T.equal(roster.unspentPlayerCash, 155,
            "uncapped leftover gear fund goes directly to the player")

        -- Vanilla-style archetype baselines (General has Fitness 4 / Strength 4; Medic adds FirstAid 3)
        local genBase = Budget.GetArchetypeBaseline("general")
        T.equal(genBase.cost, 0, "general archetype costs 0")
        T.equal(genBase.skills.Fitness, 4, "general starts with Fitness 4")
        T.equal(genBase.skills.Strength, 4, "general starts with Strength 4")
        local medBase = Budget.GetArchetypeBaseline("medic")
        T.equal(medBase.cost, 4, "medic archetype costs 4 pts")
        T.equal(medBase.skills.FirstAid, 3, "medic starts with First Aid 3")
        T.equal(medBase.skills.Fitness, 4, "medic starts with Fitness 4")

        -- Player Funding & Crew Training traits adjust party funds & companion points
        local fundedRoster = Budget.EvaluateRoster({
            PNC_HasBrother = { fields = { archetypeID = "general" } },
        }, { "PNC_HasBrother" }, {
            playerContext = { socialTraitIDs = { "PNC_WellFunded", "PNC_CapableCrew" } },
        })
        T.equal(fundedRoster.partyGearBudget, 950, "$250 base + $700 Well-Funded = $950")
        T.equal(fundedRoster.unspentPlayerCash, 950, "all unspent funds go to player")
        T.equal(fundedRoster.slots.PNC_HasBrother.pointsBudget, 11, "8 base + 3 Capable Crew = 11 pts")

        -- Solo player (0 companions) with Pre-War Savings still gets full $1,250 cash
        local soloRoster = Budget.EvaluateRoster({}, {}, {
            playerContext = { socialTraitIDs = { "PNC_PreWarSavings" } },
        })
        T.equal(soloRoster.unspentPlayerCash, 1250, "solo Pre-War Savings grants $1,250 to player")

        -- Dead Broke halves party fund and Green Crew reduces companion points by 3
        local brokeRoster = Budget.EvaluateRoster({
            PNC_HasBrother = { fields = { archetypeID = "general" } },
        }, { "PNC_HasBrother" }, {
            playerContext = { socialTraitIDs = { "PNC_DeadBroke", "PNC_GreenCrew" } },
        })
        T.equal(brokeRoster.partyGearBudget, 125, "Dead Broke halves $250 -> $125")
        T.equal(brokeRoster.slots.PNC_HasBrother.pointsBudget, 5, "Green Crew reduces 8 -> 5 pts")

        -- Blacklisted item is rejected
        local blockedEval = Budget.EvaluateBlueprint({
            startingItems = { { type = "Mod.OPMinigun", stack = 1 } },
        })
        T.falsy(blockedEval.valid, "MarketSense blacklisted item rejected")
        T.equal(blockedEval.errors[1].code, "blacklisted_item", "error code reports blacklist")

        -- Pricing revision bump invalidates cache automatically
        priceTable["Base.BaseballBat"].price = 120
        pricingRev = 2
        T.equal(Budget.GetItemPrice("Base.BaseballBat"), 120, "pricing revision invalidates price cache")
    end)

    T.test("new_negative_traits_mechanical_hooks_and_vanilla_xp_lookup_fix", function()
        loadCoreTraitStack()
        PNC.Health = PNC.Health or { Internal = {} }
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_Health/PNC_Health_Incapacitation.lua")

        -- 1. Vitality scaling for pnc_glass_jaw (-25%) and pnc_hemophiliac (-15%)
        local baseRec = { npcTraits = {}, skills = { Strength = 0, Fitness = 0 } }
        local frailRec = { npcTraits = { pnc_glass_jaw = true }, skills = { Strength = 0, Fitness = 0 } }
        local thinRec = { npcTraits = { pnc_hemophiliac = true }, skills = { Strength = 0, Fitness = 0 } }
        local baseVit = PNC.Health.ComputeVitalityMax(baseRec, 1)
        local frailVit = PNC.Health.ComputeVitalityMax(frailRec, 1)
        local thinVit = PNC.Health.ComputeVitalityMax(thinRec, 1)
        T.truthy(frailVit < baseVit, "pnc_glass_jaw reduces downed vitality")
        T.truthy(thinVit < baseVit, "pnc_hemophiliac reduces downed vitality")

        -- 2. Firearm penalty for pnc_shaky_hands
        local firearmMods = PNC.NPCTraitEffects.ResolveFirearmModifiers({ npcTraits = { pnc_shaky_hands = true } })
        T.truthy(firearmMods.aimTimeMultiplier > 1.2, "pnc_shaky_hands slows firearm aim time")
        T.truthy(firearmMods.hitChanceBias < -0.05, "pnc_shaky_hands lowers firearm accuracy")

        -- 3. Work & boredom penalty for pnc_slacker + unhappiness penalty for pnc_gloom_prone
        T.truthy(PNC.NPCTraitEffects.GetBehaviorModifier({ npcTraits = { pnc_slacker = true } }, "work") < 0,
            "pnc_slacker lowers work motivation")
        T.truthy(PNC.NPCTraitEffects.GetConditionRateMultiplier({ npcTraits = { pnc_gloom_prone = true } }, "unhappiness", 1) > 1.3,
            "pnc_gloom_prone accelerates unhappiness gain")

        -- 4. Carry capacity penalty for pnc_bad_back (0.78x)
        PNC.Inventory = PNC.Inventory or { Internal = {} }
        T.load("ProjectHoomans", "shared", "PNC/Core/Inventory/PNC_Inventory/Model/PNC_Inventory_State.lua")
        local normalCap = PNC.Inventory.Internal.buildBaseCarryWeight({ npcTraits = {} })
        local badBackCap = PNC.Inventory.Internal.buildBaseCarryWeight({ npcTraits = { pnc_bad_back = true } })
        T.truthy(badBackCap < normalCap * 0.85, "pnc_bad_back reduces carry weight")

        -- 5. Vanilla XP trait lookup fix in PNC_Skills_Curves via PlayerNeedsModel.HasTrait
        local fastMult = PNC.Skills.Curves.ResolveXPMultiplier({ vanillaTraits = { fastlearner = true }, vanillaTraitsAuthored = true }, "Carpentry", 1)
        local slowMult = PNC.Skills.Curves.ResolveXPMultiplier({ vanillaTraits = { slowlearner = true }, vanillaTraitsAuthored = true }, "Carpentry", 1)
        local pacMult = PNC.Skills.Curves.ResolveXPMultiplier({ vanillaTraits = { pacifist = true }, vanillaTraitsAuthored = true }, "LongBlunt", 1)
        T.truthy(fastMult > 1.2, "FastLearner boosts NPC skill XP via vanillaTraits")
        T.truthy(slowMult < 0.8, "SlowLearner slows NPC skill XP via vanillaTraits")
        T.truthy(pacMult < 0.8, "Pacifist slows NPC combat skill XP via vanillaTraits")
    end)

    T.test("budget_aware_attribute_reroll_and_autofit", function()
        local Budget = loadCoreTraitStack()
        MarketSense = {
            GetPricingRevision = function() return 1 end,
            GetPriceDetails = function(fullType)
                if fullType == "Base.Shotgun" then return { price = 220, category = "Weapon" } end
                if fullType == "Base.Crowbar" then return { price = 70, category = "Weapon" } end
                return { price = 20, category = "Misc" }
            end,
            IsItemBlacklisted = function(fullType) return fullType == "Mod.BannedGun" end,
        }
        Budget.ResetPriceCache()

        -- 20 distinct seeds must ALWAYS generate valid within-budget companion builds
        for seed = 101, 120 do
            local draft = { archetypeID = "general", authoredFields = {} }
            Budget.GenerateAttributes(draft, seed)
            local eval = Budget.EvaluateBlueprint(draft)
            T.truthy(eval.valid, "seed " .. tostring(seed) .. " generates valid build")
            T.truthy(eval.pointsRemaining >= 0, "seed " .. tostring(seed) .. " never overspends points")
            T.equal(#eval.unsupportedVanilla, 0, "no unsupported vanilla traits generated")
            T.equal(#eval.skillViolations, 0, "no skill cap violations generated")
            T.equal(#(draft.dynamicTraits or {}), 0, "never writes duplicate dynamicTraits")
        end

        -- AutoFit trims over-budget preset cleanly
        local bloated = {
            archetypeID = "general",
            skillLevels = { Aiming = 9, LongBlade = 7 },
            npcTraits = { "pnc_veteran", "pnc_hardy", "pnc_ironnerves" },
            vanillaTraits = { "Illiterate", "FastLearner" },
            dynamicTraits = { "pnc_secondwind" },
            startingItems = {
                { type = "Mod.BannedGun", stack = 1 },
                { type = "Base.Shotgun", stack = 2 }, -- $440
                { type = "Base.Crowbar", stack = 1 }, -- $70
            },
        }
        local fitted, info = Budget.AutoFitDraft(bloated, 250)
        T.truthy(info.changed, "AutoFit reports mutation")
        local after = Budget.EvaluateBlueprint(fitted)
        T.truthy(after.valid, "AutoFit produces a valid blueprint")
        T.truthy(after.pointsRemaining >= 0, "AutoFit brings points within budget")
        T.truthy(after.gearCost <= 250, "AutoFit trims gear within $250 budget")
        T.equal(#after.blacklistedItems, 0, "AutoFit removes blacklisted items")
        T.equal(#after.unsupportedVanilla, 0, "AutoFit removes unsupported vanilla traits")
    end)

    T.test("server_customization_service_enforces_budget_and_forwards_unspent_cash", function()
        local Budget = loadCoreTraitStack()
        T.load("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_RelationshipKindRegistry.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Traits/PNC_StartingCompanionTraits.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Identity/PNC_NPCAuthoring.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Identity/PNC_StartingCompanionCustomization.lua")

        MarketSense = {
            GetPricingRevision = function() return 1 end,
            GetPriceDetails = function(fullType)
                if fullType == "Base.Shotgun" then return { price = 400, category = "Weapon" } end
                if fullType == "Base.Bandage" then return { price = 20, category = "Medical" } end
                return { price = 15, category = "Misc" }
            end,
            IsItemBlacklisted = function() return false end,
        }
        Budget.ResetPriceCache()
        SandboxVars.ProjectHoomans.StartingCompanionBudgetMode = 1
        SandboxVars.ProjectHoomans.StartingCompanionPoints = 8
        SandboxVars.ProjectHoomans.StartingCompanionGearBudget = 250
        SandboxVars.ProjectHoomans.StartingCompanionKeepUnspentCash = true

        local receivedCash = nil
        PNC.PlayerCharacters = { GetCharacterUUID = function() return "char-1" end }
        PNC.StartingCompanionTraits.ResolveSelections = function()
            return { PNC.StartingCompanionTraits.GetDefinition("PNC_HasBrother") }, "selected"
        end
        PNC.StartingCompanions = {
            Ensure = function(_, _, _, opts)
                receivedCash = opts and opts.unspentPlayerCash or nil
                return true, "granted", {}
            end,
        }

        package.loaded["PNC/Companions/PNC_StartingCompanionCustomizationService"] = nil
        T.load("ProjectHoomans", "server", "PNC/Companions/PNC_StartingCompanionCustomizationService.lua")
        local Service = PNC.StartingCompanionCustomizationService
        Service.Reset()

        -- 1. Tampered over-budget envelope is rejected on server
        local bpOver = PNC.NPCAuthoring.Blueprint.New({ id = "starter:PNC_HasBrother", generationSeed = 7 })
        bpOver = PNC.NPCAuthoring.Blueprint.Set(bpOver, "skills.baseLevels", { Aiming = 6 }) -- 12 pts > 8
        local envOver = PNC.StartingCompanionCustomization.BuildEnvelope({ PNC_HasBrother = bpOver }, { "PNC_HasBrother" })
        local okOver, reasonOver = Service.Receive({}, envOver)
        T.falsy(okOver, "server rejects over-budget companion envelope")
        T.equal(reasonOver, "budget_rejected:points_over_budget", "exact server rejection reason")

        -- 2. Compliant envelope validates and forwards capped unspent cash ($150 cap from $230 left)
        Service.Reset()
        local bpOk = PNC.NPCAuthoring.Blueprint.New({ id = "starter:PNC_HasBrother", generationSeed = 8 })
        bpOk = PNC.NPCAuthoring.Blueprint.Set(bpOk, "skills.baseLevels", { Aiming = 3 }) -- 4 pts <= 8
        bpOk = PNC.NPCAuthoring.Blueprint.Set(bpOk, "startingItems", { { type = "Base.Bandage", stack = 1 } }) -- $20
        local envOk = PNC.StartingCompanionCustomization.BuildEnvelope({ PNC_HasBrother = bpOk }, { "PNC_HasBrother" })
        local okValid, reasonValid = Service.Receive({}, envOk)
        T.truthy(okValid, "server accepts compliant envelope: " .. tostring(reasonValid))
        Service.Ensure({}, "char-1", 1)
        T.equal(receivedCash, 230, "uncapped unspent cash ($230) forwarded for player inventory grant")
    end)

    T.test("core_loadout_resolver_skip_archetype_kit_prevents_free_bag_and_walkie_bleed", function()
        T.addPackagePaths()
        local Actors = require("PsychopatzCore/Actors/PsychopatzActors")
        require("PsychopatzCore/Actors/PsychopatzLoadoutBuiltins")
        local plan = Actors.Archetypes:ResolvePlan("general", {
            seed = 42,
            isFemale = false,
            skipArchetypeKit = true,
            startingItems = {
                { fullType = "Base.Crowbar", equippedSlot = "primary" },
            },
        })
        T.truthy(plan, "ResolvePlan succeeds with skipArchetypeKit")
        T.falsy(plan.bagType, "no wild archetype backpack bleeds when skipArchetypeKit=true")
        local sawWalkie, sawBag, sawCrowbar, sawClothing = false, false, false, false
        for _, item in ipairs(plan.starterItems or {}) do
            local ft = tostring(item.fullType or item.type or "")
            local lower = string.lower(ft)
            if string.find(lower, "walkie", 1, true) then sawWalkie = true end
            if string.find(lower, "bag_", 1, true)
                or string.find(lower, "backpack", 1, true)
                or string.find(lower, "duffel", 1, true)
                or string.find(lower, "satchel", 1, true)
            then
                sawBag = true
            end
            if ft == "Base.Crowbar" then sawCrowbar = true end
            if string.sub(tostring(item.key or ""), 1, 10) == "tmpl:look:" then sawClothing = true end
        end
        T.falsy(sawWalkie, "no free walkie-talkie bleeds into starting companion")
        T.falsy(sawBag, "no free backpack bleeds into starting companion")
        T.truthy(sawCrowbar, "explicitly purchased startingItems are preserved")
        T.truthy(sawClothing, "cosmetic clothing outfit is preserved")
    end)
end)

T.finish()
