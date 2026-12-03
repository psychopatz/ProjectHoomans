-- Consolidated ProjectHoomans domain test suite: semantics_convo_engine/semantics_convo_engine_hotel (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("semantics_convo_engine.semantics_convo_engine_hotel", function()
    T.test("semantic_inventory_service", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        MarketSense = {
            GetPriceDetails = function(fullType)
                if fullType == "Base.Sardines" then
                    return {
                        primary = "FoodSeafoodPerishable",
                        category = "Food",
                        tags = { "FoodSeafoodPerishable" },
                        expandedTags = { "FoodSeafoodPerishable", "FoodSeafood", "Food" },
                        priceHeuristic = { role = "edible" },
                    }
                end
                if fullType == "Base.Rifle" then
                    return {
                        primary = "FirearmRifle",
                        category = "Weapon",
                        tags = { "FirearmRifle" },
                        expandedTags = {
                            "FirearmRifle", "Firearm", "WeaponRanged", "Weapon",
                        },
                    }
                end
                if fullType == "Base.WaterBottle" then
                    return {
                        primary = "LiquidWater",
                        category = "Liquid",
                        tags = { "LiquidWater" },
                        expandedTags = { "LiquidWater", "LiquidBeverage", "Liquid" },
                        priceHeuristic = { role = "edible" },
                    }
                end
                if fullType == "Base.Seed" then
                    return {
                        primary = "FoodSeed",
                        category = "Food",
                        tags = { "FoodSeed" },
                        expandedTags = { "FoodSeed", "Food" },
                        priceHeuristic = { role = "seed" },
                    }
                end
                if fullType == "Base.BeverageWater" then
                    return {
                        primary = "BeverageWater",
                        category = "Food",
                        tags = { "BeverageWater" },
                        expandedTags = { "BeverageWater", "Beverage", "Food" },
                    }
                end
                if fullType == "Base.CoffeeBeans" then
                    return {
                        primary = "FoodCoffee",
                        category = "Food",
                        tags = { "FoodCoffee" },
                        expandedTags = { "FoodCoffee", "FoodNonPerishable", "Food" },
                    }
                end
                if fullType == "Base.LiquidCoffee" then
                    return {
                        primary = "LiquidCoffee",
                        category = "Liquid",
                        tags = { "LiquidCoffee" },
                        expandedTags = { "LiquidCoffee", "LiquidBeverage", "Liquid" },
                    }
                end
                if fullType == "Base.ResourceFuel" then
                    return {
                        primary = "ResourceFuel",
                        category = "Resource",
                        tags = { "ResourceFuel" },
                        expandedTags = { "ResourceFuel", "Resource" },
                    }
                end
                if fullType == "Base.LiquidFuel" then
                    return {
                        primary = "LiquidFuel",
                        category = "Liquid",
                        tags = { "LiquidFuel" },
                        expandedTags = { "LiquidFuel", "LiquidIndustrial", "Liquid" },
                    }
                end
                if fullType == "Base.GardenSeed" then
                    return {
                        primary = "GardeningSeed",
                        category = "Building",
                        tags = { "GardeningSeed" },
                        expandedTags = { "GardeningSeed", "Gardening", "Building" },
                    }
                end
                if fullType == "Base.Axe" then
                    return {
                        primary = "WeaponAxe",
                        category = "Weapon",
                        tags = { "WeaponAxe" },
                        expandedTags = { "WeaponAxe", "WeaponMelee", "Weapon" },
                    }
                end
                if fullType == "Base.Radio" then
                    return {
                        primary = "ElectronicsRadio",
                        category = "Electronics",
                        tags = { "ElectronicsRadio" },
                        expandedTags = { "ElectronicsRadio", "Electronics" },
                    }
                end
                if fullType == "Base.CannedFood" then
                    return {
                        primary = "FoodNonPerishableCanned",
                        category = "Food",
                        tags = { "FoodNonPerishableCanned" },
                        expandedTags = { "FoodNonPerishableCanned", "FoodNonPerishable", "Food" },
                    }
                end
                return {
                    primary = "FoodStaple",
                    category = "Food",
                    tags = { "FoodStaple" },
                    expandedTags = { "FoodStaple", "Food" },
                    priceHeuristic = { role = "edible" },
                }
            end,
            GetTags = function(fullType)
                local details = MarketSense.GetPriceDetails(fullType)
                return {
                    primary = details.primary,
                    category = details.category,
                    tags = details.tags,
                    expandedTags = details.expandedTags,
                }
            end,
            GetItemCapabilities = function(fullType)
                return { fullType = fullType, capabilities = {} }
            end,
        }
        PNC = {
            Semantics = {},
            Core = { IsAuthority = function() return true end },
        }

        local Service = T.load(
            "ProjectHoomans",
            "server",
            "PNC/Semantics/Inventory/PNC_SemanticInventoryQueryService.lua"
        )

        local result, reason = Service.Query({
            id = "npc-test",
            inventory = {
                revision = 4,
                items = {
                    fish = { id = "fish", type = "Base.Sardines", stack = 2 },
                    soup = { id = "soup", type = "Base.Soup", stack = 1 },
                },
            },
        }, {
            concept = "SEAFOOD",
            text = "seafoods",
        })
        T.equal(reason, "found", "MarketSense seafood query resolves")
        T.equal(result.status, "found", "query reports found")
        T.equal(result.totalCount, 2, "query aggregates matching stack quantity")
        T.equal(result.distinctItems, 1, "query returns matching item count")
        T.equal(result.items[1].fullType, "Base.Sardines",
            "query returns the concrete matching inventory item")
        T.equal(result.items[1].classification.category, "food",
            "query preserves normalized MarketSense classification")

        local empty, emptyReason = Service.Query({
            inventory = {
                revision = 5,
                items = { soup = { id = "soup", type = "Base.Soup", stack = 1 } },
            },
        }, { concept = "SEAFOOD", text = "seafood" })
        T.equal(emptyReason, "empty", "query distinguishes an empty category")
        T.equal(empty.status, "empty", "empty query is safe and deterministic")

        local categorizedRecord = {
            inventory = {
                revision = 6,
                items = {
                    fish = { id = "fish", type = "Base.Sardines", stack = 2 },
                    soup = { id = "soup", type = "Base.Soup", stack = 1 },
                    rifle = { id = "rifle", type = "Base.Rifle", stack = 1 },
                    water = { id = "water", type = "Base.WaterBottle", stack = 1 },
                    seed = { id = "seed", type = "Base.Seed", stack = 1 },
                },
            },
        }
        local food, foodReason = Service.Query(categorizedRecord, {
            concept = "FOOD",
        })
        T.equal(foodReason, "found",
            "food questions use MarketSense edible capabilities")
        T.equal(food.totalCount, 3,
            "food category includes edible stacks but excludes drink and seed")
        local beverage, beverageReason = Service.Query(categorizedRecord, {
            concept = "BEVERAGE",
        })
        T.equal(beverageReason, "found",
            "beverage questions use MarketSense drinkable capabilities")
        T.equal(beverage.items[1].fullType, "Base.WaterBottle",
            "beverage query finds a liquid classified through MarketSense")
        local rifleResult, rifleReason = Service.Query(categorizedRecord, {
            concept = "RIFLE",
        })
        T.equal(rifleReason, "found",
            "specific firearm queries use expanded MarketSense tags")
        T.equal(rifleResult.items[1].fullType, "Base.Rifle",
            "rifle queries preserve the concrete subtype")

        local taxonomyRecord = {
            inventory = {
                revision = 7,
                items = {
                    liquidWater = {
                        id = "liquidWater", type = "Base.WaterBottle", stack = 1,
                    },
                    beverageWater = {
                        id = "beverageWater", type = "Base.BeverageWater", stack = 2,
                    },
                    foodCoffee = {
                        id = "foodCoffee", type = "Base.CoffeeBeans", stack = 1,
                    },
                    liquidCoffee = {
                        id = "liquidCoffee", type = "Base.LiquidCoffee", stack = 1,
                    },
                    resourceFuel = {
                        id = "resourceFuel", type = "Base.ResourceFuel", stack = 1,
                    },
                    liquidFuel = {
                        id = "liquidFuel", type = "Base.LiquidFuel", stack = 1,
                    },
                    gardenSeed = {
                        id = "gardenSeed", type = "Base.GardenSeed", stack = 4,
                    },
                    foodSeed = {
                        id = "foodSeed", type = "Base.Seed", stack = 1,
                    },
                    axe = { id = "axe", type = "Base.Axe", stack = 1 },
                    radio = { id = "radio", type = "Base.Radio", stack = 1 },
                    cannedFood = {
                        id = "cannedFood", type = "Base.CannedFood", stack = 2,
                    },
                },
            },
        }
        local water, waterReason = Service.Query(taxonomyRecord, { concept = "WATER" })
        T.equal(waterReason, "found",
            "water spans both MarketSense beverage and liquid tag branches")
        T.equal(water.distinctItems, 2,
            "water alternatives match both classified item families")
        T.equal(water.totalCount, 3, "water alternatives preserve stack counts")
        local coffee, coffeeReason = Service.Query(taxonomyRecord, {
            concept = "COFFEE",
        })
        T.equal(coffeeReason, "found",
            "coffee spans MarketSense food and liquid tag branches")
        T.equal(coffee.distinctItems, 2,
            "coffee alternatives do not require disjoint tags simultaneously")
        local fuel, fuelReason = Service.Query(taxonomyRecord, { concept = "FUEL" })
        T.equal(fuelReason, "found",
            "fuel spans the resource and liquid tag branches")
        T.equal(fuel.distinctItems, 2,
            "fuel alternatives match both MarketSense classifications")
        local seeds, seedsReason = Service.Query(taxonomyRecord, { concept = "SEED" })
        T.equal(seedsReason, "found",
            "seed questions span edible seed and gardening seed branches")
        T.equal(seeds.distinctItems, 2,
            "seed alternatives preserve MarketSense root distinctions")
        local melee, meleeReason = Service.Query(taxonomyRecord, {
            concept = "MELEE_WEAPON",
        })
        T.equal(meleeReason, "found",
            "melee questions use the expanded weapon hierarchy")
        T.equal(melee.items[1].fullType, "Base.Axe",
            "melee hierarchy resolves a concrete axe item")
        local radio, radioReason = Service.Query(taxonomyRecord, {
            concept = "RADIO",
        })
        T.equal(radioReason, "found",
            "electronics subtype queries use MarketSense leaf tags")
        T.equal(radio.items[1].fullType, "Base.Radio",
            "radio query resolves the electronics subtype")
        local canned, cannedReason = Service.Query(taxonomyRecord, {
            concept = "PRESERVED_FOOD",
        })
        T.equal(cannedReason, "found",
            "preserved food includes the dedicated MarketSense canned branch")
        T.equal(canned.items[1].fullType, "Base.CannedFood",
            "canned goods query preserves its concrete item classification")
        local allItems, allReason = Service.Query(categorizedRecord, {
            concept = "ANY_ITEM",
            text = "items",
        })
        T.equal(allReason, "found", "generic possession questions return items")
        T.equal(allItems.totalCount, 6,
            "generic possession results aggregate all bounded inventory stacks")
        T.equal(allItems.distinctItems, 5,
            "generic possession results preserve distinct inventory entries")

        local authoritativeRecord = {
            id = "npc-authoritative",
            alive = true,
            inventory = {
                revision = 9,
                items = {
                    fish = { id = "fish", type = "Base.Sardines", stack = 2 },
                },
            },
        }
        PNC.Registry = {
            Get = function(id)
                return tostring(id or "") == authoritativeRecord.id
                    and authoritativeRecord or nil
            end,
        }
        local rejected = Service.HandleRequest({
            requestID = "inventory:unauthorized",
            npcID = authoritativeRecord.id,
            rawText = "Do you have seafood?",
            normalizedText = "do you have seafood",
            confidence = 0.93,
            query = { concept = "SEAFOOD", text = "seafood" },
        }, { player = {}, npcID = authoritativeRecord.id })
        T.equal(rejected.status, "failed",
            "network players cannot query without a conversation lease")
        T.equal(rejected.reason, "conversation_token_required",
            "missing authorization stays explicit")

        local payload = Service.HandleRequest({
            requestID = "inventory:1",
            npcID = authoritativeRecord.id,
            rawText = "Do you have seafood?",
            normalizedText = "do you have seafood",
            confidence = 0.93,
            query = { concept = "SEAFOOD", text = "seafood" },
        }, { internal = true })
        T.equal(payload.status, "found",
            "authoritative inventory ingress returns a bounded result")
        T.equal(payload.requestID, "inventory:1",
            "authoritative ingress preserves request correlation")
        T.equal(payload.npcID, authoritativeRecord.id,
            "authoritative ingress preserves the addressed NPC")
        T.equal(payload.inventoryRevision, 9,
            "authoritative ingress includes the inventory revision")

        local possessionPayload = Service.HandleRequest({
            requestID = "inventory:list-all",
            npcID = authoritativeRecord.id,
            rawText = "What do you have?",
            normalizedText = "what do you have",
            confidence = 0.96,
            query = { concept = "ANY_ITEM", text = "items" },
        }, { internal = true })
        T.equal(possessionPayload.status, "found",
            "the validated inventory transport preserves open-list queries")
        T.equal(possessionPayload.totalCount, 2,
            "open-list transport uses the authoritative NPC inventory")
    end)

    T.test("semantic_item_selector", function()
        -- uses shared kernel T
        T.addPackagePaths()

        MarketSense = {
            GetTags = function(fullType)
                if fullType == "Base.Apple" then
                    return {
                        primary = "FOOD",
                        category = "FRUIT",
                        tags = { "APPLE", "EDIBLE" },
                        expandedTags = { "Food.Fruit" },
                        themes = { "survival" },
                    }
                end
                return { primary = "TOOL", category = "HAND" }
            end,
            GetItemCapabilities = function(fullType)
                return {
                    fullType = fullType,
                    capabilities = {
                        edible = fullType == "Base.Apple",
                        sharp = fullType == "Base.Knife",
                    },
                }
            end,
        }

        PNC = { Semantics = {} }
        T.load(
            "ProjectHoomans",
            "server",
            "PNC/Semantics/Inventory/PNC_SemanticItemSelector.lua"
        )
        local Selector = PNC.Semantics.ItemSelector
        local record = {
            inventory = {
                items = {
                    appleB = { id = "appleB", type = "Base.Apple", stack = 1 },
                    knifeA = { id = "knifeA", type = "Base.Knife", stack = 1 },
                    locked = {
                        id = "locked", type = "Base.Apple", stack = 1,
                        interactionLocked = true,
                    },
                },
            },
        }

        local selected, reason = Selector.Find(record, {
            tags = { "apple" },
            capabilities = { "edible" },
            quantity = 1,
        })
        T.truthy(selected, "MarketSense tags select the apple")
        T.equal(reason, "matched", "tag selection returns a stable result")
        T.equal(selected.itemID, "appleB", "locked items are not selected")
        T.equal(selected.fullType, "Base.Apple", "fullType is primitive")
        T.equal(record.inventory.items.appleB.stack, 1,
            "selection does not mutate inventory")

        local exact, exactReason = Selector.Find(record, {
            fullType = "Base.Knife",
        })
        T.equal(exactReason, "matched", "exact selection does not need a tag")
        T.equal(exact.itemID, "knifeA", "exact fullType selects the knife")

        local named, namedReason = Selector.Find(record, {
            text = "apples",
        })
        T.equal(namedReason, "matched", "item text matching accepts plurals")
        T.equal(named.itemID, "appleB",
            "item text matching uses the authoritative full type")

        local typo, typoReason = Selector.Find(record, {
            text = "aple",
        })
        T.equal(typoReason, "matched", "bounded item typo matching is local")
        T.equal(typo.itemID, "appleB",
            "item typo matching resolves against the full type")

        MarketSense.GetItemCapabilities = nil
        Selector.ClearCache()
        local tagsWithoutCapabilities, tagsWithoutCapabilitiesReason = Selector.Find(
            record, { tags = { "apple" } })
        T.equal(tagsWithoutCapabilitiesReason, "matched",
            "MarketSense tag queries do not require capability classification")
        T.equal(tagsWithoutCapabilities.itemID, "appleB",
            "tag queries remain usable with the optional capability API absent")

        MarketSense = nil
        Selector.ClearCache()
        local unavailable, unavailableReason = Selector.Find(record, {
            tags = { "apple" },
        })
        T.falsy(unavailable, "tag selection is not guessed without MarketSense")
        T.equal(unavailableReason, "classification_unavailable",
            "missing classification is observable to the caller")
        local exactWithoutMarketSense, exactWithoutReason = Selector.Find(record, {
            fullType = "Base.Apple",
        })
        T.equal(exactWithoutReason, "matched",
            "exact selection remains local without MarketSense")
        T.equal(exactWithoutMarketSense.itemID, "appleB",
            "exact selection still identifies the item")
    end)

    T.test("semantic_llm_result", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        PNC = { Semantics = {} }

        local Result = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Semantics/PNC_SemanticLLMResult.lua"
        )
        local contract = Result.DescribeContract()
        T.equal(contract.outputField, "semantic_ir",
            "LLM contract names the structured output field")
        T.equal(contract.fields.confidence, "number",
            "LLM contract exposes confidence explicitly")

        local ir, reason = Result.Normalize({
            semantic_ir = {
                intent = "QUESTION",
                speech_act = "QUESTION",
                subject = "LOCATION",
                target = { text = "john", unresolved = true },
                confidence = 0.72,
            },
        }, {
            rawText = "Where did John go?",
        })
        T.truthy(ir, "LLM result uses the common Semantic IR")
        T.equal(reason, nil, "valid LLM result has no reason")
        T.equal(ir.provenance.provider, "llm", "LLM provenance is stable")
        T.equal(ir.provenance.parser, "llm_semantic",
            "LLM parser provenance is stable")
        T.equal(ir.target.unresolved, true,
            "LLM entity uncertainty remains in the IR")

        local inventoryIR, inventoryReason = Result.Normalize({
            semantic_ir = {
                intent = "QUESTION",
                speech_act = "QUESTION",
                subject = "INVENTORY",
                inventory_query = {
                    mode = "LIST",
                    concept = "SEAFOOD",
                    text = "seafood",
                },
                confidence = 0.91,
            },
        }, {
            rawText = "Do you have seafood?",
        })
        T.truthy(inventoryIR, "LLM inventory IR uses the common contract")
        T.equal(inventoryReason, nil, "valid LLM inventory IR has no reason")
        T.equal(inventoryIR.inventoryQuery.concept, "SEAFOOD",
            "provider normalization preserves inventory query semantics")

        local malformed, malformedReason = Result.Normalize({
            semantic_ir = { intent = 7, confidence = 0.72 },
        })
        T.falsy(malformed, "invalid LLM results are rejected")
        T.equal(malformedReason, "invalid_intent",
            "invalid LLM results expose the validation reason")
    end)

    T.test("semantic_local_route", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local originalRequire = require
        local originalPsychopatzCore = PsychopatzCore
        local originalPNC = PNC
        local originalInputClass = PsychopatzConversationLLMInput
        local llmCalls = 0
        local registeredFallbacks = {}

        PsychopatzCore = {
            Conversation = {
                Text = {
                    Resolve = function(value)
                        return value and (value.fallback
                            or registeredFallbacks[value.key]) or ""
                    end,
                    RegisterFallback = function(key, value)
                        registeredFallbacks[key] = value
                        return value
                    end,
                },
            },
        }
        PNC = {}
        PNC.ConvoEngine = PNC.ConvoEngine or {}
        PNC.Client = {
            RequestSemanticSocialInteraction = function()
                return true, nil, { accepted = true, status = "dispatched" }
            end,
        }
        PsychopatzConversationLLMInput = {
            new = function(_, x, y, width, height, options)
                return { x = x, y = y, width = width, height = height, options = options }
            end,
        }

        local gameTime = {}
        function gameTime:getWorldAgeHours() return 49.5 end
        function gameTime:getTimeOfDay() return 13.5 end
        function gameTime:getHour() return 13 end
        function gameTime:getMinutes() return 30 end
        local climate = {}
        function climate:getPrecipitationIntensity() return 0.4 end
        function climate:isRaining() return true end
        function climate:getFogIntensity() return 0 end
        getGameTime = function() return gameTime end
        getClimateManager = function() return climate end
        getTimeInMillis = function() return 1000 end

        local traceEntries = {}
        PsychopatzCore.DebugTrace = {
            IsEnabled = function() return true end,
            Record = function(definition)
                traceEntries[#traceEntries + 1] = definition
                return true
            end,
        }

        local Semantic = T.load(
            "PsychopatzCore",
            "common",
            "PsychopatzCore/Semantics/PsychopatzSemantic.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Semantics/PNC_SemanticCatalog.lua"
        )
        -- Gate evaluation is a Conversation-owned provider. Load the authored rule
        -- implementation explicitly in this semantic-only composition test.
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Conversation/Blocks/PNC_ConversationRules.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/Policy.lua"
        )
        local providerReady = true
        PNC.PBrainZ = {
            IsProviderAvailable = function() return providerReady end,
            Submit = function()
                llmCalls = llmCalls + 1
                error("LLM must not be called for a greeting")
            end,
        }

        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Context.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Presentation.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Actions.lua"
        )

        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/Dialogue/Suggestions.lua")

        -- The production widget dependencies are UI-only. Keep the routing test
        -- headless while preserving the real Core parser, Hoomans catalog, policy,
        -- router, and input spokes.
        require = function() return true end
        local Input = T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Trace.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_ProviderFallback.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Presentation.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Presentation_Interaction.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Presentation_Choices.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Navigation.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission.lua"
        )
        for _, spoke in ipairs({
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission_Receipts.lua",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission_Compound.lua",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission_Single_Preflight.lua",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission_Single_Interpretation.lua",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission_Single_Commit.lua",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission_Single.lua",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission_Gossip.lua",
        }) do
            T.load(
                "ProjectHoomans",
                "client",
                spoke
            )
        end
        for _, spoke in ipairs({
            "PNC/ConvoEngine/Dialogue/Input_FrameSupport.lua",
            "PNC/ConvoEngine/Dialogue/Input_NavigationFrames.lua",
            "PNC/ConvoEngine/Dialogue/Input_SubmissionFrames_Conversation.lua",
            "PNC/ConvoEngine/Dialogue/Input_SubmissionFrames_Navigation.lua",
            "PNC/ConvoEngine/Dialogue/Input_SubmissionFrames.lua",
            "PNC/ConvoEngine/Dialogue/Input_State.lua",
        }) do
            T.load(
                "ProjectHoomans",
                "client",
                spoke
            )
        end
        require = originalRequire
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/Semantics/PNC_SemanticGiftLifecycle.lua"
        )

        local queued = {}
        local session = {
            characterUUID = "player-one",
            conversationID = "conversation-one",
            append = function(self, speaker, value, metadata)
                self.lastAppend = {
                    speaker = speaker, value = value, metadata = metadata,
                }
                return { messageID = "message-one" }
            end,
            queueMessage = function(self, speaker, payload, metadata)
                queued[#queued + 1] = {
                    speaker = speaker, payload = payload, metadata = metadata,
                }
            end,
        }
        local view = {
            spec = {
                npcID = "npc-alice",
                context = {
                    identityState = "known",
                    npcName = "Alice",
                    npcFullName = "Alice",
                    relationshipState = "Acquaintance",
                    conversationTopic = "whats_up",
                    entry = {
                        snapshot = {
                            activeBehavior = "Fishing:WAITING",
                            healthState = "injured",
                            needs = {
                                hunger = 0.10,
                                thirst = 0.82,
                                fatigue = 0.20,
                            },
                        },
                    },
                },
            },
            session = session,
            isConversationInteractive = function() return true end,
        }

        local initialContext = Input.Internal.ShallowContext(view)
        T.equal(initialContext.currentTopic, "whats_up",
            "authored conversation topic enters semantic context before input")
        T.truthy(type(initialContext.semanticEntityIndex) == "table",
            "context projection builds the semantic entity index")
        T.truthy(type(initialContext.semanticEntityIndex.candidates) == "table"
            and #initialContext.semanticEntityIndex.candidates > 0,
            "known conversation identities remain available as entity candidates")

        local missingRouter, missingReason = Input.Internal.RouterFor({})
        T.equal(missingRouter, nil,
            "router lifecycle declines a view without a conversation session")
        T.equal(missingReason, "conversation_unavailable",
            "missing sessions keep their explicit router reason")

        local initialRouter, routerReason = Input.Internal.RouterFor(view)
        T.truthy(initialRouter, "router lifecycle initializes a conversation router")
        T.equal(routerReason, nil, "router initialization has no rejection reason")
        T.equal(view.session.semanticDialogueContext.currentTopic, "whats_up",
            "authored topic initializes semantic context state")

        local existingSemanticState = view.session.semanticDialogueState
        local partialSession = {
            characterUUID = "player-two",
            semanticDialogueState = existingSemanticState,
        }
        local partialView = { spec = view.spec, session = partialSession }
        Input.Internal.RouterFor(partialView)
        T.equal(partialSession.semanticDialogueState, existingSemanticState,
            "router lifecycle preserves an existing semantic state")
        T.equal(partialSession.semanticDialogueContext.currentTopic, "whats_up",
            "authored topic initializes context when semantic state already exists")

        local accepted, reason = Input.Submit(view, "hello there")
        T.equal(accepted, true, "greeting is accepted locally")
        T.equal(reason, nil, "local greeting has no rejection reason")
        T.equal(#queued, 2, "local greeting queues its two-turn response plan")
        T.equal(queued[1].payload.fallback, "Hey there. Wet one today.",
            "greeting can use the live weather context")
        T.equal(queued[1].payload.text, "Hey there. Wet one today.",
            "live semantic payload keeps readable fallback text")
        T.equal(view.lastSemanticDialogueResult.decision.route, "deterministic",
            "greeting never enters the LLM route")
        T.equal(llmCalls, 0,
            "recognized greeting stays local even when the provider is ready")

        T.equal(registeredFallbacks["semantic.command.accepted"], "Okay.",
            "semantic policy registers a readable history fallback")
        T.equal(registeredFallbacks["semantic.ask_clarification"],
            "I'm not sure what you mean.",
            "clarification history fallback is registered")
        T.equal(view.session.semanticDialogueState.currentTopic, "greeting",
            "greeting updates the compact conversation topic")
        T.equal(traceEntries[1].event, "semantic_input_local",
            "local greeting emits an opt-in semantic route trace")
        T.equal(traceEntries[1].data.route, "deterministic",
            "local route trace records deterministic routing")
        T.equal(traceEntries[1].data.pattern, "pnc.social.greet",
            "local route trace records the matched semantic pattern")
        T.equal(traceEntries[1].data.providerUsed, false,
            "local route trace records that no provider was used")

        local timeAccepted = Input.Submit(view, "what time is it")
        T.equal(timeAccepted, true, "time question is accepted locally")
        T.equal(queued[3].payload.fallback, "It's 1:30 PM.",
            "time question uses the live local clock snapshot")
        T.equal(view.session.semanticDialogueState.currentTopic, "time",
            "time question updates the current topic")

        local dayAccepted = Input.Submit(view, "what day is it")
        T.equal(dayAccepted, true, "calendar question is accepted locally")
        T.equal(queued[4].payload.fallback, "It's day 2.",
            "calendar question uses the live world day snapshot")
        T.equal(view.session.semanticDialogueState.currentTopic, "time",
            "calendar question remains in the time topic")

        local weatherAccepted = Input.Submit(view, "is it raining")
        T.equal(weatherAccepted, true, "weather question is accepted locally")
        T.equal(queued[5].payload.fallback,
            "It is raining right now. I would wait for a break.",
            "weather question uses the live climate snapshot")
        T.equal(view.session.semanticDialogueState.currentTopic, "weather",
            "weather question updates the current topic")

        local activityAccepted = Input.Submit(view, "what are you doing")
        T.equal(activityAccepted, true, "activity question is accepted locally")
        T.equal(queued[6].payload.fallback,
            "Fishing is a solid way to secure fresh food.",
            "activity question uses the NPC's current behavior projection")
        T.equal(view.session.semanticDialogueState.currentTopic, "activity",
            "activity question updates the current topic")

        local wellbeingAccepted = Input.Submit(view, "are you okay")
        T.equal(wellbeingAccepted, true, "wellbeing question is accepted locally")
        T.truthy(string.find(string.lower(queued[7].payload.fallback or ""),
            "water", 1, true),
            "wellbeing response uses bounded NPC need pressure")
        T.equal(view.session.semanticDialogueState.currentTopic, "wellbeing",
            "wellbeing question updates the current topic")

        providerReady = false
        local offlineGreetingAccepted = Input.Submit(view, "hello there")
        T.equal(offlineGreetingAccepted, true,
            "greeting remains local when the provider is disabled")
        local weatherFallbacks = {
            ["Hey there. Wet one today."] = true,
            ["Rain's not letting up anytime soon."] = true,
            ["Keep dry if you can out there."] = true,
            ["Miserable weather, but we're still kicking."] = true,
            ["Ground's completely soaked out there."] = true,
            ["Cold rain like this makes everything harder."] = true,
            ["Watch your footing in this mud."] = true,
            ["Rain makes it hard to hear them coming. Stay alert."] = true,
            ["Good day to stay under a solid roof if you've got one."] = true,
            ["At least the rain washes away the tracks. Stay dry."] = true,
        }
        T.truthy(weatherFallbacks[queued[8].payload.fallback],
            "provider-disabled greeting still uses the bounded local response pool")
        T.equal(queued[8].payload.semanticTemplateID,
            "hoomans.flow.greeting.opening.rain",
            "provider-disabled greeting retains canonical semantic template provenance")
        T.truthy(tostring(queued[8].payload.text or "") ~= "",
            "provider-disabled greeting retains readable realized text")
        T.equal(view.lastSemanticDialogueResult.decision.route, "deterministic",
            "provider-disabled greeting remains on the deterministic route")
        T.equal(llmCalls, 0,
            "provider-disabled greeting never attempts the LLM")

        local insultBefore = #queued
        local insultAccepted = Input.Submit(view, "fuck you")
        T.equal(insultAccepted, true,
            "recognized hostile language remains responsive without the provider")
        T.equal(#queued, insultBefore + 1,
            "recognized hostile language queues one local response")
        T.equal(view.lastSemanticDialogueResult.decision.route, "deterministic",
            "recognized hostile language stays on the deterministic route")
        T.equal(view.lastSemanticDialogueResult.decision.branch,
            "HOSTILE_REMARK_RECEIVED",
            "recognized hostile language selects its local branch")
        T.falsy(string.find(queued[#queued].payload.fallback,
            "I'm not sure what you mean.", 1, true),
            "recognized hostile language does not use generic clarification")
        T.equal(llmCalls, 0,
            "provider-disabled hostile language never attempts the LLM")

        local typoInsultAccepted = Input.Submit(view, "fuk you")
        T.equal(typoInsultAccepted, true,
            "a misspelled hostile remark remains responsive without the provider")
        T.equal(view.lastSemanticDialogueResult.decision.route, "deterministic",
            "a misspelled hostile remark stays on the local route")
        T.equal(view.lastSemanticDialogueResult.ir.diagnostics.fuzzyMatch, true,
            "the live input route exposes typo correction diagnostics")
        T.equal(llmCalls, 0,
            "provider-disabled typo handling never attempts the LLM")

        local unavailableBefore = #queued
        local unavailableAccepted = Input.Submit(
            view, "Can you do something about this?"
        )
        T.equal(unavailableAccepted, true,
            "ambiguous input remains responsive when the provider is disabled")
        T.equal(llmCalls, 0,
            "provider-disabled ambiguous input does not attempt an LLM call")
        T.equal(#queued, unavailableBefore + 1,
            "provider-disabled ambiguity queues one deterministic response")
        T.equal(queued[#queued].payload.fallback, "I'm not sure what you mean.",
            "provider-disabled ambiguity uses deterministic clarification")
        T.falsy(string.find(queued[#queued].payload.fallback, "Give me a moment", 1, true),
            "provider-disabled ambiguity never emits the legacy wait placeholder")

        local semanticRouter = Input.Internal.RouterFor(view)
        local entityPreview = semanticRouter:Preview("help Alice")
        T.equal(entityPreview.accepted, true,
            "known conversation entity is accepted locally")
        T.equal(entityPreview.ir.target.id, "npc-alice",
            "conversation context supplies the current NPC identity candidate")
        T.equal(entityPreview.ir.diagnostics.unresolvedEntity, false,
            "known conversation entity is resolved before policy")
        T.truthy(Semantic, "Core semantic parser remains the active parser")

        view.spec.context.entry.snapshot.needs.hunger = 0.82
        view.spec.context.entry.snapshot.needs.thirst = 0.10
        view.spec.context.entry.snapshot.needs.fatigue = 0.10
        local offerAccepted = Input.Submit(view, "who wants an apple")
        T.equal(offerAccepted, true, "item offers stay on the local route")
        T.equal(view.lastSemanticDialogueResult.decision.branch,
            "OFFER_RECEIVED", "offers select a dedicated semantic branch")
        T.truthy(string.find(string.lower(queued[#queued].payload.fallback or ""),
            "could i have", 1, true),
            "a hungry NPC asks the player for permission to take an offered item")
        local pendingConsent = PNC.Semantics.GiftLifecycle.PendingOfferConsent(
            session, nil, nil, nil)
        T.equal(pendingConsent.query, "apple",
            "a concrete spoken offer stages its item for the consent turn")
        T.equal(pendingConsent.candidates[1].npcID, "npc-alice",
            "the pending offer is bound to the NPC who asked for it")

        view.spec.context.entry.snapshot.needs.hunger = 0.10
        local declinedOffer = Input.Submit(view, "who wants an apple")
        T.equal(declinedOffer, true, "a non-hungry NPC can decline locally")
        T.equal(queued[#queued].payload.fallback,
            "No thanks, I'm not hungry.",
            "offer response changes with the NPC's current need state")
        T.equal(PNC.Semantics.GiftLifecycle.PendingOfferConsent(session), nil,
            "a declined offer clears the previous pending consent")

        local identityAccepted = Input.Submit(view, "im psycho btw")
        T.equal(identityAccepted, true,
            "natural identity introductions are accepted by the local route")
        T.equal(view.lastSemanticDialogueResult.decision.route, "deterministic",
            "natural identity introductions never enter the LLM route")
        T.equal(view.lastSemanticDialogueResult.ir.provenance.pattern,
            "pnc.identity.self_name_im_plain",
            "natural identity introductions use the identity grammar")
        T.equal(llmCalls, 0,
            "natural identity introductions do not call the LLM")

        -- An identity claim has an authoritative response.  The local semantic
        -- branch must not also queue its provisional exchange line, or one utterance
        -- appears as two contradictory NPC replies in the live conversation.
        local identityEvents = {}
        local identityQueue = {}
        PNC.Client = {
            RequestNPCKnowledgeTopic = function(npcID, topicID, options)
                identityEvents[#identityEvents + 1] = {
                    kind = "identity_disclosure",
                    npcID = npcID,
                    topicID = topicID,
                    options = options,
                }
                return true
            end,
            SubmitSemanticIdentity = function(npcID, options)
                identityEvents[#identityEvents + 1] = {
                    kind = options and options.kind,
                    npcID = npcID,
                    options = options,
                }
                return true
            end,
        }
        local identitySession = {
            characterUUID = "player-one",
            conversationID = "identity-conversation",
            append = function(self, speaker, value, metadata)
                self.lastAppend = { speaker = speaker, value = value, metadata = metadata }
                return { messageID = "identity-message" }
            end,
            queueMessage = function(self, speaker, payload, metadata)
                identityQueue[#identityQueue + 1] = {
                    speaker = speaker, payload = payload, metadata = metadata,
                }
            end,
        }
        local identityView = {
            spec = {
                npcID = "npc-identity",
                context = {
                    identityState = "unknown",
                    npcName = "Mara",
                    npcFullName = "Mara Vale",
                    relationshipState = "FirstMeet",
                    conversationTopic = "greeting",
                },
            },
            session = identitySession,
            isConversationInteractive = function() return true end,
        }
        -- The native ask-name callback enters the same real parser/response queue.
        local IdentityChoice = T.load("ProjectHoomans", "client",
            "PNC/Conversation/Blocks/PNC_ConversationIdentityChoice.lua")
        PsychopatzCore.Conversation.instance = identityView
        local nameChoice = IdentityChoice.Build("npc-identity", { canAskName = true })
        nameChoice.action()
        T.equal(#identityQueue, 1, "native name choice queues the semantic name prompt")
        identityQueue = {}
        T.equal(Input.Submit(identityView, "what is your name"), true,
            "identity question starts the authoritative exchange")
        T.equal(#identityQueue, 1,
            "identity question has one local request response")
        T.equal(Input.Submit(identityView, "im psycho"), true,
            "identity claim is submitted to the authority")
        T.equal(#identityQueue, 1,
            "identity claim does not queue a contradictory provisional response")
        T.equal(identityEvents[1].kind, "identity_claim",
            "identity claim uses the authoritative identity transport")

        -- The landing What's up shortcut uses its semantic frame, without an LLM.
        local smallTalkQueue = {}
        local smallTalkView = {
            spec = { npcID = "npc-small-talk", context = { identityState = "unknown" } },
            session = {
                conversationID = "small-talk-native",
                append = function() return { messageID = "small-talk" } end,
                queueMessage = function(_, _, payload) smallTalkQueue[#smallTalkQueue + 1] = payload end,
            },
            isConversationInteractive = function() return true end,
        }
        local shortcut = PNC.ConvoEngine.DialogueSuggestions.BuildShortcutFrame({
            candidateID = "conversation.landing:whats_up", topic = "whats_up",
            utterance = "What's up?", labelFallback = "What's up?",
            extensions = { route = "semantic_hub", hubID = "whats_up", canonicalConcept = "WHATS_UP" },
        }, 0)
        local shortcutAccepted, shortcutReason = Input.SubmitSemanticFrame(smallTalkView, shortcut)
        T.truthy(shortcutAccepted, "native What's up shortcut is accepted: " .. tostring(shortcutReason))
        T.truthy(#smallTalkQueue > 0, "native What's up shortcut queues a local NPC reply")

        local cognitionDispatch
        PNC.Client.RequestSemanticCognition = function(npcID, request)
            cognitionDispatch = { npcID = npcID, request = request }
            return true, "queued"
        end
        identityView.spec.context.conversationLifecycleState = {
            token = "identity-conversation-token",
        }
        local cognitionAccepted, cognitionStatus =
            Input.Internal.RequestCognitionForIR(identityView, {
                intent = "QUESTION",
                subject = "brother",
                extensions = { facts = { brother = { status = "unknown" } } },
                target = { id = "npc-relative" },
            })
        T.equal(cognitionAccepted, true,
            "unknown NPC facts use the narrow cognition request")
        T.equal(cognitionStatus, "queued",
            "cognition transport status is preserved")
        T.equal(cognitionDispatch.npcID, "npc-identity",
            "cognition request is bound to the current conversation NPC")
        T.equal(cognitionDispatch.request.targetID, "npc-relative",
            "cognition request carries only the resolved target identifier")
        T.equal(cognitionDispatch.request.conversationToken,
            "identity-conversation-token",
            "cognition request retains the conversation lease token")

        local localFactAccepted, localFactReason =
            Input.Internal.RequestCognitionForIR(identityView, {
                intent = "QUESTION",
                subject = "TIME",
                target = { id = "npc-relative" },
            })
        T.falsy(localFactAccepted,
            "local world facts do not use the cognition network adapter")
        T.equal(localFactReason, "local_world_fact",
            "local fact requests keep their explicit skip reason")
        local knownFactAccepted, knownFactReason =
            Input.Internal.RequestCognitionForIR(identityView, {
                intent = "QUESTION",
                subject = "brother",
                extensions = { facts = { brother = { status = "known" } } },
                target = { id = "npc-relative" },
            })
        T.falsy(knownFactAccepted,
            "known NPC facts do not issue duplicate cognition requests")
        T.equal(knownFactReason, "fact_already_known",
            "known fact requests keep their explicit skip reason")

        PNC = originalPNC
        PsychopatzCore = originalPsychopatzCore
        PsychopatzConversationLLMInput = originalInputClass
    end)

    T.test("semantic_location_observation", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {
            RuntimeRole = { AllowsClientCode = function() return true end },
        }

        local candidate = {
            kind = "camp_site",
            scope = "room",
            siteID = "site-house",
            roomID = "room-hallway",
            roomType = "HALLWAY",
            label = "hallway",
            x = 10,
            y = 20,
            z = 0,
        }
        local enumerateCalls = 0
        PNC = {
            Semantics = {
                ClientCampSiteHints = {
                    Enumerate = function(context, options)
                        enumerateCalls = enumerateCalls + 1
                        T.equal(context.cell, "loaded-cell",
                            "location observation passes the loaded cell to the adapter")
                        T.equal(options.maxRooms, 8,
                            "location observation keeps a bounded room cap")
                        return { candidate }
                    end,
                },
            },
        }

        local Observation = T.load(
            "ProjectHoomans",
            "client",
            "PNC/Semantics/PNC_SemanticLocationObservation.lua"
        )

        local fixture = Observation.Observe({
            locationObservation = {
                schemaVersion = 1,
                kind = "semantic_location_observation",
                source = "harness_fixture",
                campSiteCandidates = { candidate },
            },
        })
        T.equal(fixture.source, "harness_fixture",
            "harness supplies the shared compact location observation contract")
        T.equal(fixture.campSiteCandidates[1].roomID, "room-hallway",
            "fixture preserves stable primitive CampSite identity")

        local generated = Observation.Observe({
            player = { x = 10, y = 20, z = 0 },
            selectionOrigin = { x = 10, y = 20, z = 0 },
            cell = "loaded-cell",
        }, { maxCampSites = 8 })
        T.equal(generated.source, "client_loaded_cell",
            "production observation is sourced from the loaded client cell")
        T.equal(generated.campSiteCandidates[1].roomID, "room-hallway",
            "production observation projects the adapter primitives")
        T.equal(enumerateCalls, 1,
            "location observation enumerates once for a bounded cache key")

        Observation.ClearCache()
        local refreshed = Observation.Observe({
            locationObservation = generated,
            player = { x = 10, y = 20, z = 0 },
            selectionOrigin = { x = 10, y = 20, z = 0 },
            cell = "loaded-cell",
        }, { maxCampSites = 8 })
        T.equal(refreshed.source, "client_loaded_cell",
            "generated observations are re-observed rather than treated as durable state")
        T.equal(enumerateCalls, 2,
            "refresh reuses the adapter after a bounded observation expiry")
    end)

    T.test("semantic_marketsense_consumption", function()
        -- uses shared kernel T
        T.addPackagePaths()

        MarketSense = {
            GetPriceDetails = function(fullType)
                if fullType == "Base.Apple" then
                    return {
                        primary = "Food",
                        tags = { "Food", "FoodFruits" },
                        expandedTags = { "Food.Fruits" },
                        priceHeuristic = { role = "edible" },
                    }
                end
                if fullType == "Base.WaterBottle" then
                    return {
                        primary = "Food",
                        tags = { "Beverage", "BeverageWater", "LiquidWater" },
                        expandedTags = { "Food.Beverage", "Liquid.Water" },
                        priceHeuristic = { role = "edible" },
                    }
                end
                if fullType == "Base.EmptyBottle" then
                    return {
                        primary = "Container",
                        tags = { "Container", "ContainerLiquid" },
                        priceHeuristic = { role = "container" },
                    }
                end
                if fullType == "Base.Seed" then
                    return {
                        primary = "Food",
                        tags = { "Food", "FoodSeed" },
                        priceHeuristic = { role = "seed" },
                    }
                end
                return { primary = "Misc", tags = { "Misc" } }
            end,
            GetTags = function(fullType)
                local details = MarketSense.GetPriceDetails(fullType)
                return {
                    primary = details.primary,
                    category = details.primary,
                    tags = details.tags,
                    expandedTags = details.expandedTags,
                }
            end,
        }

        PNC = { Semantics = {} }
        local Adapter = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Semantics/PNC_SemanticMarketSenseAdapter.lua"
        )

        local apple = Adapter.EnrichClassification("Base.Apple", {
            primary = "food",
            tags = { food = true },
        }, {})
        T.equal(apple.semanticCapabilities.edible, true,
            "MarketSense food role derives edible capability")
        T.equal(apple.capabilities.edible, true,
            "derived edible capability is exposed to selectors")
        T.equal(apple.marketRole, "edible",
            "MarketSense role is retained for diagnostics")

        local water = Adapter.EnrichClassification("Base.WaterBottle", {
            primary = "food",
        }, {})
        T.equal(water.semanticCapabilities.drinkable, true,
            "beverage taxonomy derives drinkable capability")
        T.equal(water.semanticCapabilities.edible, false,
            "beverage taxonomy prevents water from becoming an eat target")
        T.equal(water.semanticCapabilities.consumable, true,
            "drinkable items are consumable")

        local emptyBottle = Adapter.EnrichClassification("Base.EmptyBottle", {
            primary = "container",
        }, {})
        T.equal(emptyBottle.semanticCapabilities.refillable, true,
            "empty liquid containers derive refillable capability")
        T.equal(emptyBottle.semanticCapabilities.drinkable, false,
            "empty liquid containers are explicitly blocked as drinkable")

        local seed = Adapter.EnrichClassification("Base.Seed", {
            primary = "food",
        }, {})
        T.equal(seed.semanticCapabilities.edible, false,
            "MarketSense seed role blocks edible inference")

        local Semantic = T.load(
            "PsychopatzCore",
            "common",
            "PsychopatzCore/Semantics/PsychopatzSemantic.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Semantics/PNC_SemanticCatalog.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Semantics/PNC_SemanticConsumptionCatalog.lua"
        )
        local Policy = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/Policy.lua"
        )

        local Parser = Semantic.Parser
        local eat = Parser.Parse("well, eat it")
        T.equal(eat.intent, "REQUEST", "eat is a request")
        T.equal(eat.action, "EAT", "eat is compositional action semantics")
        T.equal(eat.object.reference, "IT", "eat captures a pronoun object")
        T.equal(eat.object.unresolved, true,
            "pronoun resolution remains a context concern")

        local drink = Parser.Parse("could you drink your water")
        T.equal(drink.action, "DRINK", "drink parses with polite prefix")
        T.equal(drink.object.concept, "WATER",
            "known water concept is retained in the object slot")

        local refill = Parser.Parse("refill the bottle")
        T.equal(refill.action, "REFILL", "refill parses compositionally")
        T.equal(refill.object.text, "bottle",
            "unknown world item names remain bounded captures")

        local locallyHandled = Policy.Decide(Parser.Parse("eat apple"), nil, {
            llmEnabled = false,
        })
        T.equal(locallyHandled.branch, "COMMAND_ACCEPTED",
            "recognized consumption enters the local task path")
        T.equal(locallyHandled.route, "deterministic",
            "local consumption does not invoke the LLM")

        local implicit = Parser.Parse("eat")
        T.equal(implicit.action, "EAT", "bare eat is recognized")
        T.equal(implicit.object.reference, "IT",
            "bare eat creates an implicit discourse reference")
        T.equal(implicit.object.implicit, true,
            "implicit object provenance is visible")

        local use = Parser.Parse("use it")
        T.equal(use.action, "CONSUME",
            "generic use routes through the existing consumable task")
        T.equal(use.object.reference, "IT",
            "use-it references remain discourse-resolved")
        T.equal(use.object.unresolved, true,
            "generic use does not choose an item before capability resolution")

        local Selector = T.load(
            "ProjectHoomans",
            "server",
            "PNC/Semantics/Inventory/PNC_SemanticItemSelector.lua"
        )
        local record = {
            inventory = {
                items = {
                    apple = { id = "apple", type = "Base.Apple", stack = 1 },
                    water = { id = "water", type = "Base.WaterBottle", stack = 1 },
                },
            },
        }
        local selectedApple, appleReason = Selector.Find(record, {
            capabilities = { "edible" },
        })
        T.equal(appleReason, "matched",
            "semantic edible capability selects through MarketSense")
        T.equal(selectedApple.itemID, "apple",
            "semantic edible selection rejects the water bottle")
        local selectedWater, waterReason = Selector.Find(record, {
            capabilities = { "drinkable" },
        })
        T.equal(waterReason, "matched",
            "semantic drinkable capability selects through MarketSense")
        T.equal(selectedWater.itemID, "water",
            "semantic drinkable selection finds the beverage")
        local selectedAppleMap, appleMapReason = Selector.Find(record, {
            capabilities = { edible = true },
        })
        T.equal(appleMapReason, "matched",
            "boolean capability maps are accepted at the selector boundary")
        T.equal(selectedAppleMap.itemID, "apple",
            "contextual capability maps select the compatible item")
    end)

    T.test("semantic_native_choice_admission", function()
        -- uses shared kernel T
        T.addPackagePaths()
        PsychopatzCore = { Conversation = {} }
        PNC = { ConvoEngine = { DialogueInput = { Internal = {} } } }
        PNC.ConvoEngine = PNC.ConvoEngine or {}
        local Input = PNC.ConvoEngine.DialogueInput
        local Internal = Input.Internal
        local frame = { kind = "semantic_conversation_category", candidateID = "knowledge", requestRevision = 0 }
        local router = { state = { sequence = 0 } }
        Internal.Suggestions = { IsConversationCategoryFrame = function(f) return f.kind == frame.kind end }
        Internal.Interactive = function() return true end
        Internal.RouterFor = function() return router end
        Internal.suggestionText = function() return "What's up?" end
        Internal.suggestionTooltip = function() return "" end
        Internal.authoredRootChoice = function() return nil end
        Internal.preserveAuthoredValue = function(v) return v end
        Internal.restoreSemanticChoices = function() end
        Internal.recordSemanticChoiceClick = function() end
        T.load("ProjectHoomans", "client", "PNC/ConvoEngine/Dialogue/Input_FrameSupport.lua")
        T.load("ProjectHoomans", "client", "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Presentation_Choices.lua")
        local routed = 0
        Input.SubmitSemanticFrame = function(view, clicked)
            local accepted, reason = Internal.BeginDirectFrame(view, clicked)
            if accepted then
                routed = routed + 1
                Internal.FinishDirectFrame(view, reason)
            end
            return accepted, reason
        end
        -- Use Core's actual selectChoice/clearChoices lifecycle, with only text,
        -- history and widgets excluded from this headless admission test.
        local nativeRequire = require
        require = function() end
        local Session = T.load("PsychopatzCore", "common_client",
            "PsychopatzCore/UI/Conversation/PsychopatzConversationSession.lua")
        require = nativeRequire
        local view = { spec = { context = {} }, semanticSuggestions = {
            candidates = { { id = "knowledge", frame = frame } },
        } }
        view.session = setmetatable({ conversationID = "native", choices = {}, queue = {},
            context = {}, finishPending = function() end,
            setPresentedChoices = function(self, rows) self.choices = rows end,
        }, { __index = Session })
        local rows = Internal.PresentSemanticChoices(view, {})
        view.session.choices = rows
        T.truthy(view.session:selectChoice(rows[1]), "Core accepts the visible choice")
        T.equal(routed, 1, "native choice must survive Core clearing its presented rows")
        T.equal(view.semanticCoreChoiceFrame, nil, "native dispatch scope is cleared")
        local accepted, reason = Internal.BeginDirectFrame(view, frame)
        T.falsy(accepted, "an unpresented direct frame must still be rejected")
        T.equal(reason, "suggestion_not_presented", "presentation validation stays enforced")
        -- Duplicate/stale frames must not acquire a second accepted receipt.
        rows[1].action()
        T.equal(routed, 1, "duplicate click must not execute again")
        view.session.semanticSuggestionReceipts = {}
        router.state.sequence = 1
        rows[1].action()
        T.equal(view.lastSemanticSuggestionReason, "stale_suggestion", "native dispatch still checks revision")
        T.equal(routed, 1, "stale choice must not execute")
        router.state.sequence = 0
        view.semanticSuggestions.candidates[1].enabled = false
        local disabled = Internal.PresentSemanticChoices(view, {})
        T.falsy(disabled[1].action(), "disabled choice cannot enter native dispatch scope")
        T.equal(routed, 1, "disabled choice must not execute")
    end)

    T.test("semantic_navigation", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        PNC = {}
        PNC.ConvoEngine = PNC.ConvoEngine or {}

        local Semantic = T.load(
            "PsychopatzCore",
            "common",
            "PsychopatzCore/Semantics/PsychopatzSemantic.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/Policy.lua"
        )
        local Policy = PNC.ConvoEngine.DialoguePolicy
        local IR = Semantic.IR

        local navigation = IR.New({
            kind = "semantic_navigation_frame",
            rawText = "Let's talk about something else.",
            normalizedText = "lets talk about something else",
            intent = "NAVIGATE",
            speechAct = "NAVIGATE",
            subject = "CONVERSATION_TOPIC",
            extensions = {
                topic = "conversation_navigation",
                navigationKind = "subject_change",
            },
            confidence = 1,
            provenance = {
                provider = "suggestion",
                parser = "semantic_navigation_frame",
                pattern = "subject_change",
            },
        })

        local decision = Policy.Decide(navigation, nil, {
            llmEnabled = false,
            npcID = "mara-navigation",
        })

        T.equal(decision.branch, "SEMANTIC_NAVIGATION_RECEIVED",
            "navigation frames use the semantic navigation branch")
        T.equal(decision.response.templateID,
            "hoomans.conversation.acknowledged.default",
            "subject-change navigation selects a semantic response")
        T.contains(decision.response.fallback,
            "All right.",
            "subject-change navigation has visible acknowledgement copy")
    end)

    T.test("semantic_player_emote_realization", function()
        -- uses shared kernel T
        local SHARED = T.path("ProjectHoomans", "shared", "")
        local CLIENT = T.path("ProjectHoomans", "client", "")
        T.addPackagePaths()

        local queued = {}
        local executed
        local state = { snapshots = {} }
        local target = { id = "npc-one", name = "Mara" }
        local player = {
            getUsername = function() return "player-one" end,
        }

        PNC = {
            Core = {
                Now = function() return 1234 end,
                GenerateID = function(prefix) return tostring(prefix) .. ":one" end,
            },
            Network = { ClientState = state },
            NPCIdentityPresentation = {
                GetName = function(value) return value.name or value.id end,
            },
            Registry = {
                Get = function(id) return id == target.id and target or nil end,
                GetLiveZombie = function() return nil end,
            },
            Client = {
                ExecutePlayerEmoteInteraction = function(emoteID, context)
                    executed = { emoteID = emoteID, context = context }
                    return true
                end,
            },
            CompanionTargetResolver = {
                SCOPE_SOCIAL = "social",
                ResolveRecipients = function()
                    return { targets = { target }, target = target }
                end,
            },
        }

        package.preload["PNC/Knowledge/PNC_NPCIdentityPresentation"] =
            function() return PNC.NPCIdentityPresentation end
        package.preload["PNC/Commands/PNC_CompanionTargetResolver"] =
            function() return PNC.CompanionTargetResolver end

        ISEmoteRadialMenu = {
            PNCCompanionCommandsInstalled = false,
            init = function() end,
            emote = function() return "vanilla-original" end,
            icons = {},
        }
        package.preload["ISUI/ISEmoteRadialMenu"] = function()
            return ISEmoteRadialMenu
        end

        T.load(SHARED .. "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua")
        T.load(SHARED .. "PNC/ConvoEngine/Dialogue/RealizationAuthority.lua")
        T.load(SHARED .. "PNC/ConvoEngine/CompanionSpeech.lua")
        T.load(SHARED .. "PNC/Core/Commands/PNC_VanillaEmoteInteractions.lua")
        T.load(CLIENT .. "PNC/Commands/PNC_CompanionCommandPresentation.lua")
        T.load(CLIENT .. "PNC/Commands/PNC_CompanionCommandEmotes.lua")

        local presentation = PNC.CompanionCommandPresentation
        presentation.EnqueueSpeech = function(speechEventID, speaker, actor, context,
            options)
            queued[#queued + 1] = {
                speechEventID = speechEventID,
                speaker = speaker,
                actor = actor,
                context = context,
                options = options,
            }
            return true
        end

        local result = ISEmoteRadialMenu:emote("wavehi")

        T.equal(result, "vanilla-original",
            "vanilla emote animation remains on the native radial path")
        T.truthy(executed, "player emote gameplay request remains dispatched")
        T.truthy(executed.context.responsePlanID,
            "player emote context records semantic provenance")
        T.equal(#queued, 1, "player emote speech is queued once")
        T.equal(queued[1].speechEventID, "semantic.emote.player.wavehi",
            "player emote is queued by its semantic realization identity")
        T.equal(queued[1].options.semanticRealization.responsePlanID,
            "semantic.emote.player",
            "queued player emote carries the semantic response plan")
        T.equal(queued[1].options.semanticRealization.realizationFamily,
            "emote_player",
            "queued player emote carries the semantic realization family")
        T.equal(queued[1].options.semanticRealization.realizationID,
            "semantic.emote.player.wavehi",
            "queued player emote carries the gesture realization identity")
        T.equal(executed.emoteID, "wavehi",
            "player emote gameplay request keeps the canonical gesture")
        T.equal(executed.context.responsePlanID, "semantic.emote.player",
            "player emote dispatch carries the semantic response plan")
        T.equal(executed.context.realizationFamily, "emote_player",
            "player emote dispatch carries the semantic realization family")
        T.equal(executed.context.realizationID, "semantic.emote.player.wavehi",
            "player emote dispatch carries the gesture realization identity")
    end)

    T.test("semantic_provider", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        PNC = {}

        local Semantic = T.load(
            "PsychopatzCore",
            "common",
            "PsychopatzCore/Semantics/PsychopatzSemantic.lua"
        )

        local sourceDiagnostics = {}
        local ir, reason = Semantic.Provider.Normalize({
            semantic_ir = {
                intent = "REQUEST",
                speech_act = "REQUEST",
                action = "FETCH",
                object = { category = "WATER", quantity = "SOME" },
                confidence = 0.91,
                diagnostics = sourceDiagnostics,
            },
        }, {
            rawText = "Could you fetch water?",
            actor = { id = "player:one" },
            recipient = { id = "npc:alice" },
        }, {
            provider = "llm",
        })
        T.truthy(ir, "provider payload becomes Semantic IR")
        T.equal(reason, nil, "valid provider payload has no reason")
        T.equal(ir.intent, "REQUEST", "provider intent is normalized")
        T.equal(ir.speechAct, "REQUEST", "snake-case speech act is normalized")
        T.equal(ir.object.category, "WATER", "provider object is preserved")
        T.equal(ir.actor.id, "player:one", "context actor is attached")
        T.equal(ir.recipient.id, "npc:alice", "context recipient is attached")
        T.equal(ir.rawText, "Could you fetch water?",
            "context raw text fills the provider contract")
        T.equal(ir.provenance.provider, "llm",
            "provider provenance is explicit")
        T.equal(ir.diagnostics.providerNormalized, true,
            "normalization diagnostics are retained")
        T.falsy(sourceDiagnostics.providerNormalized,
            "provider normalization does not mutate the wire payload")

        local malformed, malformedReason = Semantic.Provider.Normalize({
            semantic_ir = {
                intent = 7,
                confidence = 0.90,
            },
        })
        T.falsy(malformed, "malformed provider IR is rejected")
        T.equal(malformedReason, "invalid_intent",
            "provider validation returns the concrete reason")
    end)

    T.test("semantic_realization_authority", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {}
        PsychopatzCore = {
            Conversation = {
                Text = {
                    RegisterFallback = function() end,
                },
            },
        }

        local Catalog = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua"
        )
        local Authority = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/RealizationAuthority.lua"
        )
        local Reactions = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Social/Reaction.lua"
        )

        local rendererCalls = 0
        PsychopatzCore.SocialFlavor = {
            Resolve = function()
                rendererCalls = rendererCalls + 1
                return "renderer must not choose this reaction"
            end,
        }

        local function resolveReaction()
            Catalog.ResetSelections()
            return Reactions.Resolve({
                eventType = "companion_command_acknowledgement",
                eventID = "authority-boundary-proof",
                context = {
                    eventType = "companion_command_acknowledgement",
                    npcID = "npc-mara",
                    currentTopic = "medical_distress",
                },
            })
        end

        local first = T.truthy(
            resolveReaction(),
            "semantic reaction resolves before presentation"
        )
        T.equal(first.responsePlanID, "semantic.companion.reaction",
            "reaction family is selected by the semantic authority")
        T.equal(first.realizationFamily, "semantic.companion.reaction",
            "realization family is stable before rendering")
        T.equal(first.realizationID, "semantic.companion.reaction.default",
            "realization identity is selected before rendering")
        T.truthy(first.responsePlan,
            "semantic authority returns the response plan before rendering")

        local firstText = first.responsePlan.turns[1].segments[1].text
        local replacement = resolveReaction()
        T.equal(rendererCalls, 0,
            "replacing the legacy renderer does not participate in semantic selection")
        T.equal(replacement.responsePlanID, first.responsePlanID,
            "renderer replacement cannot change the response plan owner")
        T.equal(replacement.realizationFamily, first.realizationFamily,
            "renderer replacement cannot change the realization family")
        T.equal(replacement.realizationID, first.realizationID,
            "renderer replacement cannot change the realization identity")
        T.equal(replacement.responsePlan.turns[1].segments[1].text, firstText,
            "renderer replacement cannot change the selected response plan")

        local direct = Authority.Resolve({
            poolID = "semantic.social.farewell.depart",
            responsePlanID = "semantic.social.farewell.depart",
            realizationFamily = "semantic.social.farewell.depart",
            act = "FAREWELL",
            topic = "farewell",
            context = { npcID = "npc-mara", socialStyle = "friendly" },
            salt = "authority-boundary-farewell",
        })
        T.truthy(direct and direct.groundedFactRefs,
            "canonical boundary always exposes bounded grounded fact references")
        T.equal(direct.selectionSource, "semantic_response_catalog",
            "selection provenance identifies the semantic catalog")

        local function representative(label, expectedPool, resolver)
            Catalog.ResetSelections()
            local result = T.truthy(resolver(), label .. " resolves through semantic authority")
            T.equal(result.responsePlanID, expectedPool,
                label .. " response plan is selected before presentation")
            T.equal(result.realizationFamily, expectedPool,
                label .. " realization family is selected before presentation")
            T.truthy(result.realizationID,
                label .. " realization identity is selected before presentation")
            T.truthy(result.responsePlan,
                label .. " response plan exists before presentation")
        end

        representative("greeting", "semantic.flow.greeting.opening", function()
            return Authority.Resolve({
                poolID = "semantic.flow.greeting.opening",
                responsePlanID = "semantic.flow.greeting.opening",
                realizationFamily = "semantic.flow.greeting.opening",
                act = "GREET",
                topic = "greeting",
                context = { npcID = "npc-mara", socialStyle = "friendly" },
                salt = "authority-boundary-greeting",
            })
        end)

        representative("farewell", "semantic.social.farewell.depart", function()
            return Authority.Resolve({
                poolID = "semantic.social.farewell.depart",
                responsePlanID = "semantic.social.farewell.depart",
                realizationFamily = "semantic.social.farewell.depart",
                act = "FAREWELL",
                topic = "farewell",
                context = { npcID = "npc-mara", socialStyle = "friendly" },
                salt = "authority-boundary-farewell-repeat",
            })
        end)

        representative("emote", "semantic.emote.reply", function()
            return Authority.Resolve({
                poolID = "semantic.emote.reply",
                responsePlanID = "semantic.emote.reply",
                realizationFamily = "semantic.emote.reply",
                act = "REACT",
                topic = "water",
                context = {
                    npcID = "npc-mara",
                    action = "thumbsup",
                    previousTopic = "water",
                },
                salt = "authority-boundary-emote",
            })
        end)

        local playerEmote = Authority.Resolve({
            poolID = "semantic.emote.player",
            responsePlanID = "semantic.emote.player",
            realizationFamily = "emote_player",
            act = "GREET",
            context = {
                npcID = "player:alice",
                action = "wavehi",
                eventType = "player_emote_wavehi",
            },
            salt = "authority-boundary-player-emote",
        })
        T.equal(playerEmote.responsePlanID, "semantic.emote.player",
            "player emote speech resolves through the semantic response pool")
        T.equal(playerEmote.realizationFamily, "emote_player",
            "player emote speech has a semantic realization family")
        T.equal(playerEmote.realizationID, "semantic.emote.player.wavehi",
            "player emote selects the gesture-specific realization")
        T.equal(playerEmote.compatibilityFlavorID, nil,
            "player emote no longer exposes the retired Flavor compatibility field")
        T.equal(playerEmote.responsePlan.dialogueAct, "GREET",
            "player emote response plan preserves the semantic act")

        representative("companion acknowledgement", "semantic.companion.reaction", function()
            return Reactions.Resolve({
                eventType = "companion_command_acknowledgement",
                eventID = "authority-boundary-companion",
                context = { eventType = "companion_command_acknowledgement" },
            })
        end)

        local campRejection = Authority.Resolve({
            poolID = "semantic.companion.reaction",
            responsePlanID = "semantic.companion.reaction",
            realizationFamily = "companion_command_reply",
            act = "REACT",
            topic = "companion_command",
            context = {
                eventType = "companion_command_rejection",
                commandID = "camp",
            },
            salt = "authority-boundary-camp-rejection",
        })
        T.equal(campRejection.realizationID,
            "semantic.companion.reaction.camp_rejected",
            "companion gameplay rejection selects semantic camp meaning first")
        T.equal(campRejection.compatibilityFlavorID, nil,
            "selected companion meaning has no retired content alias field")

        representative("combat reaction", "semantic.combat.reaction", function()
            return Reactions.Resolve({
                eventType = "combat_awareness",
                eventID = "authority-boundary-combat",
                context = { eventType = "combat_awareness" },
            })
        end)

        representative("medical distress", "semantic.medical.distress", function()
            return Reactions.Resolve({
                eventType = "medical_distress",
                eventID = "authority-boundary-medical",
                context = {
                    eventType = "medical_distress",
                    downedNeed = "bleedout",
                },
            })
        end)

        representative("leader-loss grief", "semantic.leader_loss.reaction", function()
            return Reactions.Resolve({
                eventType = "leader_loss",
                eventID = "authority-boundary-leader-loss",
                context = {
                    eventType = "leader_loss",
                    leaderGrief = "devoted",
                },
            })
        end)

        T.equal(rendererCalls, 0,
            "renderer substitution cannot select any representative reaction family")
    end)

    T.test("semantic_recycle_bin_target", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        local recycleBin = {
            getObjectName = function() return "IsoObject" end,
            getName = function() return nil end,
            getSpriteName = function() return "trashcontainers_01_16" end,
            getSprite = function()
                return { getName = function() return "trashcontainers_01_16" end }
            end,
            getID = function() return 88 end,
        }
        local calls = 0
        PNC = {
            NearbyResourceLocator = {
                FindObject = function(_, options)
                    calls = calls + 1
                    local candidate = {
                        object = recycleBin,
                        key = "trashcontainers_01_16@12:14:0#88",
                        x = 12.5, y = 14.5, z = 0,
                    }
                    return options.accept(candidate) and candidate or nil
                end,
            },
            Semantics = {},
        }

        T.load(
            "ProjectHoomans",
            "server",
            "PNC/Semantics/PNC_SemanticWorldTargetResolver.lua"
        )
        local Resolver = PNC.Semantics.WorldTargetResolver
        local target, reason = Resolver.Resolve({
            kind = "phrase",
            text = "recycle bin",
            unresolved = true,
        }, { record = { x = 10, y = 10, z = 0 } })

        T.equal(reason, nil, "recycle-bin phrase resolves without an LLM")
        T.truthy(target, "recycle-bin target is found")
        T.equal(target.kind, "recycle_bin", "alias selects the object provider")
        T.equal(target.targetID, "trashcontainers_01_16@12:14:0#88",
            "object identity is stable and primitive")
        T.equal(target.x, 12.5, "object approach x is retained")
        T.equal(target.y, 14.5, "object approach y is retained")
        T.falsy(target.object, "Java object does not cross the plan boundary")
        T.equal(calls, 1, "object lookup is bounded")

        local shortTarget, shortReason = Resolver.Resolve({
            kind = "phrase",
            text = "bin",
            unresolved = true,
        }, { record = { x = 10, y = 10, z = 0 } })
        T.truthy(shortTarget, "the short bin alias resolves without a client hint")
        T.equal(shortReason, nil, "the short bin alias has a deterministic resolution")
        T.equal(shortTarget.kind, "recycle_bin",
            "the short bin alias keeps the canonical target kind")
    end)

    T.test("semantic_reference", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        PNC = {}

        local Semantic = T.load(
            "PsychopatzCore",
            "common",
            "PsychopatzCore/Semantics/PsychopatzSemantic.lua"
        )
        T.load("PsychopatzCore", "common", "PsychopatzCore/ConvoEngine/DialogueState.lua")
        T.load("PsychopatzCore", "common", "PsychopatzCore/ConvoEngine/DialogueRouter.lua")
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Semantics/PNC_SemanticCatalog.lua"
        )
        local Policy = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/Policy.lua"
        )
        local Resolver = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/ReferenceResolver.lua"
        )

        local router = PsychopatzCore.ConvoEngine.DialogueRouter.New({
            stateSpec = { maxEvents = 4 },
            parser = Semantic.Parser.Parse,
            contextResolver = Resolver.Resolve,
            policy = Policy,
            context = { llmEnabled = false },
        })

        local first = router:Process(
            "Bring water to Sarah.",
            nil,
            { timestamp = 100 }
        )
        T.equal(first.accepted, true, "named fetch enters semantic state")
        T.equal(first.ir.object.category, "WATER", "named fetch keeps its object")
        T.equal(first.ir.target.value, "sarah", "named fetch keeps its target")
        T.equal(router:Snapshot().sequence, 1, "first utterance records one event")

        local followUp = router:Preview(
            "Bring it to him.",
            nil,
            { timestamp = 200 }
        )
        T.equal(followUp.accepted, true, "reference follow-up parses")
        T.equal(followUp.ir.object.category, "WATER",
            "it resolves to the previous semantic object")
        T.equal(followUp.ir.target.value, "sarah",
            "him resolves to the previous semantic target")
        T.equal(followUp.ir.diagnostics.contextResolutionCount, 2,
            "both discourse references are resolved")
        T.equal(followUp.ir.diagnostics.unresolvedEntity, true,
            "world entity binding remains explicit for named Sarah")
        T.equal(router:Snapshot().sequence, 1,
            "preview resolves references without recording state")

        local recordedFollowUp = router:Process(
            "Bring it to him.",
            nil,
            { timestamp = 300 }
        )
        T.equal(recordedFollowUp.accepted, true, "resolved follow-up records")
        T.equal(recordedFollowUp.event.object.category, "WATER",
            "recorded follow-up stores resolved object")
        T.equal(router:Snapshot().sequence, 2,
            "recorded follow-up advances state once")

        local takePreview = router:Preview(
            "Take this.",
            nil,
            { timestamp = 400 }
        )
        T.equal(takePreview.accepted, true, "take reference parses")
        T.equal(takePreview.ir.object.category, "WATER",
            "this resolves to the most recent object")
        T.equal(takePreview.ir.diagnostics.unresolvedEntity, false,
            "resolved object no longer blocks deterministic handling")
        T.equal(takePreview.decision.branch, "COMMAND_ACCEPTED",
            "resolved reference reaches the semantic policy")
        T.equal(takePreview.decision.actionIntent.action, "TAKE",
            "resolved reference preserves the requested action")

        local emptyRouter = PsychopatzCore.ConvoEngine.DialogueRouter.New({
            stateSpec = { maxEvents = 4 },
            parser = Semantic.Parser.Parse,
            contextResolver = Resolver.Resolve,
            policy = Policy,
            context = { llmEnabled = false },
        })
        local unresolved = emptyRouter:Preview(
            "Take this.",
            nil,
            { timestamp = 500 }
        )
        T.equal(unresolved.ir.object.reference, "THIS",
            "missing context preserves the pronoun")
        T.equal(unresolved.ir.diagnostics.unresolvedEntity, true,
            "missing context remains unresolved")
        T.equal(unresolved.decision.branch, "ASK_CLARIFICATION",
            "missing context asks for clarification")
        T.equal(emptyRouter:Snapshot().sequence, 0,
            "unresolved preview does not mutate state")
    end)

    T.test("semantic_response_catalog", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {}

        local Catalog = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua"
        )

        local default = Catalog.Select(
            "semantic.greeting",
            { npcID = "mara", worldContext = {} },
            "default"
        )
        T.equal(default.templateID, "hoomans.greeting.default",
            "response catalog exposes the stable greeting template id")
        T.contains(default.fallback, "Hey there",
            "response catalog uses the safe default greeting")

        local friendly = Catalog.Select(
            "semantic.greeting",
            {
                npcID = "mara",
                dialogueSituation = { social = { style = "friendly" } },
            },
            "friendly"
        )
        T.equal(friendly.templateID, "hoomans.greeting.friendly",
            "response pools can branch on projected NPC social style")

        local dawn = Catalog.Select(
            "semantic.greeting",
            {
                npcID = "mara",
                worldContext = { timeBand = "dawn" },
            },
            "dawn"
        )
        T.equal(dawn.templateID, "hoomans.greeting.dawn",
            "response conditions can use the cached world time band")

        local registered = Catalog.Register("test.topic_pool", {
            variants = {
                {
                    id = "test.topic.default",
                    fallback = "I hear you.",
                },
                {
                    id = "test.topic.weather",
                    fallback = "The weather is turning.",
                    when = { topic = "weather" },
                    priority = 1,
                },
            },
        })
        T.equal(registered, true,
            "domain modules can register a bounded response pool")

        local weather = Catalog.Select(
            "test.topic_pool",
            { npcID = "mara", currentTopic = "weather" },
            "weather"
        )
        T.equal(weather.id, "test.topic.weather",
            "the most specific matching response variant wins")

        local unrelated = Catalog.Select(
            "test.topic_pool",
            { npcID = "mara", currentTopic = "resources" },
            "resources"
        )
        T.equal(unrelated.id, "test.topic.default",
            "unmatched conditions fall back to the default variant")

        local navigation = Catalog.Select(
            "semantic.conversation.acknowledged",
            { npcID = "mara", subject = "CONVERSATION_TOPIC" },
            "navigation"
        )
        T.equal(navigation.templateID, "hoomans.conversation.acknowledged.default",
            "semantic navigation uses its dedicated acknowledgement response")
        T.contains(navigation.fallback, "All right.",
            "semantic navigation keeps a player-facing acknowledgement")

        Catalog.ResetSelections()
        local whatsUp = Catalog.Select(
            "semantic.question.whats_up",
            {
                npcID = "mara",
                subject = "CONVERSATION_TOPIC",
                worldContext = {},
            },
            "whats_up"
        )
        T.truthy(whatsUp,
            "what's up resolves through a dedicated semantic response pool")
        T.truthy(
            whatsUp.id == "semantic.question.whats_up.default"
                or whatsUp.id == "semantic.question.whats_up.default_alt",
            "what's up uses a bounded conversational variant")
        T.falsy(whatsUp.fallback == "Let me think about that.",
            "what's up does not use the generic question fallback")

        local rainyWhatsUp = Catalog.Select(
            "semantic.question.whats_up",
            {
                npcID = "mara",
                subject = "CONVERSATION_TOPIC",
                worldContext = { weather = { raining = true } },
            },
            "rainy_whats_up"
        )
        T.equal(rainyWhatsUp.id, "semantic.question.whats_up.weather",
            "what's up can use current weather as grounded context")

        local assaulted = Catalog.Select(
            "semantic.combat.assault.react",
            { npcID = "mara", combatReactionStyle = "aggressive" },
            "player_assaulted"
        )
        T.equal(assaulted.templateID, "hoomans.combat.assault.react.aggressive",
            "player assault reaction selects the aggression-aware semantic family")
        T.equal(assaulted.fallback, "You just made a big mistake.",
            "player assault reaction has an appropriate hostile-transition fallback")

        T.falsy(Catalog.Select("missing_pool", {}, "missing"),
            "missing pools fail safely")
    end)

    T.test("semantic_scene_observatory", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local delivered = 0
        PNC = {
            Const = {
                CMD_SEMANTIC_SCENE_SPEECH = "SemanticSceneSpeech",
            },
            Network = {
                SendToPlayer = function()
                    delivered = delivered + 1
                    return true
                end,
            },
        }

        local Providers = require "PNC/ConvoEngine/Interaction/Providers"
        local Opportunity = require "PNC/ConvoEngine/Interaction/Opportunity"
        local Runtime = require "PNC/ConvoEngine/Interaction/SceneRuntime"
        local Observatory = require
            "PNC/ConvoEngine/Interaction/SceneObservatory"

        local function projection(id, confidence)
            return {
                actor = Providers.NormalizeActor({
                    id = id,
                    capabilities = {
                        speech = true,
                        emote = true,
                        movement = true,
                    },
                    disposition = {
                        aggression = 0.2,
                        confidence = confidence or 0.5,
                        forgiveness = 0.5,
                        sociability = 0.5,
                        empathy = 0.5,
                        riskTolerance = confidence or 0.5,
                    },
                    condition = { panic = 0, stress = 0 },
                    activity = { currentTask = "idle", idle = true },
                }, "scene.observatory.test"),
                relationship = Providers.NormalizeRelationship({
                    state = "neutral",
                    familiarity = 2,
                    approval = 0,
                    respect = 0,
                }, "scene.observatory.test"),
                knowledge = Providers.NormalizeKnowledge({
                    available = true,
                    factRefs = {},
                }, "scene.observatory.test"),
                evidence = {
                    schemaVersion = 1,
                    rows = {},
                    providers = {},
                    truncated = false,
                    matched = 0,
                },
                provenance = {
                    actor = "scene.observatory.test",
                    relationship = "scene.observatory.test",
                    knowledge = "scene.observatory.test",
                },
            }
        end

        Opportunity.ResetProvidersForTests()
        local registered, registerReason = Opportunity.RegisterProvider({
            id = "scene.observatory.fixture",
            order = 1,
            stimuli = { "DANGER_CHANGED" },
            propose = function(event, context)
                return {
                    id = "observatory:" .. tostring(event.id),
                    dedupeKey = "observatory:" .. tostring(event.id),
                    priority = 10,
                    participants = context.participants,
                    audience = context.audience,
                    topic = "COMBAT",
                    ttlMs = 10000,
                    maxTurns = 4,
                    perceived = true,
                    autoContinue = false,
                    worldEvents = { event.id },
                    stimulus = {
                        type = "DANGER_CHANGED",
                        responderID = "npc-a",
                        intent = "COMBAT_HORDE_ALERT",
                        speechAct = "WARN",
                        subject = "ZOMBIE_HORDE",
                        topic = "COMBAT",
                        eventID = event.id,
                        eventRefs = { event.id },
                        worldPatch = {
                            danger = {
                                kind = "zombie_horde",
                                pressureBand = "horde",
                                nearbyCount = 8,
                                phase = "started",
                            },
                        },
                    },
                }
            end,
        })
        T.truthy(registered, registerReason or "fixture provider registers")

        local runtime = Runtime.New({
            maxActiveScenes = 4,
            maxParticipants = 4,
            maxTurns = 8,
            clock = function() return 1000 end,
        })
        local manager = Opportunity.New(runtime)
        local admitted = manager:Admit({
            type = "DANGER_CHANGED",
            id = "event:observatory:horde",
        }, {
            participants = {
                { id = "npc-a", projection = projection("npc-a", 0.5) },
                { id = "npc-b", projection = projection("npc-b", 0.9) },
            },
            audience = {
                {
                    player = { id = "observer" },
                    actorID = "observer:one",
                    role = "observer",
                },
            },
        })
        T.truthy(admitted.accepted, admitted.reason or "scene admitted")
        T.equal(delivered, 1,
            "active scene delivered one already-selected line to observer")

        local view = Observatory.Inspect({
            runtime = runtime,
            opportunityManager = manager,
            sceneID = admitted.sceneID,
            sceneLimit = 2,
            historyLimit = 4,
        })
        T.equal(view.schema, "semantic.interaction.scene.observatory.v1",
            "Scene Observatory exposes stable schema")
        T.truthy(view.readOnly, "Scene Observatory declares read-only contract")
        T.falsy(view.transcriptStored, "Scene Observatory stores no transcript")
        T.equal(view.sceneCount, 1, "focused active scene is projected")
        T.equal(view.scenes[1].id, admitted.sceneID,
            "focused scene identity is stable")
        T.equal(view.scenes[1].lod, "nearby_perceived",
            "current Scheduler LOD is inspectable")
        T.equal(view.scenes[1].participantCount, 2,
            "participant count is inspectable")
        T.equal(view.scenes[1].participants[1].kind, "npc",
            "participant roles are projected without actor records")
        T.equal(view.scenes[1].currentTurn.speakerID, "npc-a",
            "selected response speaker is inspectable")
        T.equal(view.scenes[1].currentTurn.recipientID, "npc-b",
            "event-originated recipient comes from semantic continuation target")
        T.equal(view.scenes[1].currentTurn.behaviorID,
            "behavior.scene_horde_prompt",
            "selected behavior is inspectable")
        T.equal(view.scenes[1].continuation.mode, "emit",
            "continuation decision is inspectable")
        T.equal(view.scenes[1].continuation.targetID, "npc-b",
            "continuation target is inspectable")
        T.equal(view.scenes[1].grounding.eventRefs[1],
            "event:observatory:horde",
            "grounded event identity is inspectable")
        T.equal(view.opportunity.lastAdmission.providerID,
            "scene.observatory.fixture",
            "admission provider provenance is inspectable")
        T.equal(view.opportunity.lastAdmission.audienceCount, 1,
            "audience admission count is inspectable")
        T.equal(view.opportunity.lastAdmission.delivered, 1,
            "presentation fanout count is inspectable")
        T.equal(view.explanation.outcome, "active",
            "active scene explanation is explicit")
        T.equal(view.explanation.playerChoices,
            "observer_or_non_player_recipient",
            "observer correctly receives no response authority")
        T.truthy(
            (view.runtime.scheduler.metrics.directorEvaluations or 0) >= 1,
            "Director evaluation counter is exposed")
        T.truthy(
            (view.opportunity.metrics.providerEvaluations or 0) >= 1,
            "Opportunity provider evaluation counter is exposed")

        local closed, closeReason = runtime:Close(
            admitted.sceneID, "observatory_test_complete"
        )
        T.truthy(closed, closeReason or "scene closes")

        local closedView = Observatory.Inspect({
            runtime = runtime,
            opportunityManager = manager,
            sceneID = admitted.sceneID,
        })
        T.equal(closedView.sceneCount, 0,
            "closed scene is not retained as active scene state")
        T.equal(closedView.explanation.outcome, "closed",
            "recent closure remains explainable")
        T.equal(closedView.explanation.terminationReason,
            "observatory_test_complete",
            "bounded closure ledger exposes termination reason")
        T.equal(
            closedView.recentClosures[#closedView.recentClosures].id,
            admitted.sceneID,
            "recent closure ledger retains only compact scene identity"
        )

        local source = T.read(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Interaction/SceneObservatory.lua"
        )
        T.falsy(string.find(source, "rawText", 1, true),
            "Observatory never projects raw dialogue text")
        T.falsy(string.find(source, "resolvedText", 1, true),
            "Observatory never projects realized dialogue text")
        T.falsy(string.find(source, "ModData", 1, true),
            "Observatory owns no persistent storage")
        T.falsy(string.find(source, "Events.OnTick", 1, true),
            "Observatory has no polling hook")

        Opportunity.ResetProvidersForTests()
    end)

    T.test("semantic_scene_runtime_actor_adapter", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local factID = "fact.scene.runtime.adapter"
        local records = {
            ["npc-a"] = {
                id = "npc-a",
                alive = true,
                personality = {
                    aggression = 0.8,
                    bravery = 0.7,
                    compassion = 0.2,
                    sociability = 0.9,
                    forgiveness = 0.3,
                },
                npcTraits = { pnc_brave = true, pnc_loud = true },
                conditionStats = { stress = 0.25, panic = 40 },
                needs = { hunger = 0.2, thirst = 0.3, fatigue = 0.4 },
                activeBehavior = "Guard",
                affiliation = { factionID = "faction-red" },
                social = {
                    relationships = {
                        ["npc:npc-b"] = {
                            state = "friendly",
                            familiarity = 8,
                            approval = 35,
                            respect = 20,
                        },
                    },
                },
                knowledge = { factRefs = { factID } },
            },
            ["npc-b"] = {
                id = "npc-b",
                alive = true,
                personality = {
                    aggression = 0.2,
                    bravery = 0.35,
                    compassion = 0.9,
                    sociability = 0.4,
                    forgiveness = 0.8,
                },
                npcTraits = { pnc_cautious = true },
                conditionStats = { stress = 0.1, panic = 10 },
                needs = { hunger = 0.1, thirst = 0.1, fatigue = 0.2 },
                activeBehavior = "idle",
                affiliation = { factionID = "faction-blue" },
                social = {
                    relationships = {
                        ["npc:npc-a"] = {
                            state = "guarded",
                            familiarity = 3,
                            approval = -15,
                            respect = 45,
                        },
                    },
                },
                knowledge = { factRefs = {} },
            },
            ["npc-dead"] = {
                id = "npc-dead",
                alive = false,
            },
        }

        PNC = {
            Registry = {
                Get = function(id) return records[tostring(id or "")] end,
            },
            RelationshipGraph = {
                ResolveNPCPersonality = function(record)
                    return record.personality or {}
                end,
            },
            EntityRef = {
                ForNPC = function(id) return "npc:" .. tostring(id) end,
            },
            Relationships = {
                Get = function(observerID, targetKey)
                    local record = records[observerID]
                    return record and record.social
                        and record.social.relationships
                        and record.social.relationships[targetKey] or nil
                end,
            },
            Factions = {
                GetFactionID = function(record)
                    return record and record.affiliation
                        and record.affiliation.factionID or nil
                end,
                GetRelation = function(left, right)
                    if left == "faction-red" and right == "faction-blue" then
                        return { state = "hostile" }
                    end
                    if left == "faction-blue" and right == "faction-red" then
                        return { state = "fearful" }
                    end
                    return nil
                end,
            },
            WorldKnowledge = {
                BuildConversationContext = function(record)
                    return {
                        npcGossip = {
                            factRefs = record and record.knowledge
                                and record.knowledge.factRefs or {},
                        },
                    }
                end,
            },
        }

        local Providers = require "PNC/ConvoEngine/Interaction/Providers"
        local Adapter = require
            "PNC/ConvoEngine/Interaction/ActorAdapter_ProjectHoomans"
        local Scene = require "PNC/ConvoEngine/Interaction/Scene"

        local installed = false
        for _, id in ipairs(Providers.AdapterIDs()) do
            if id == "projecthoomans.managed_npc" then installed = true end
        end
        T.truthy(installed, "production Project Hoomans actor adapter auto-installs")

        local again, againReason = Adapter.Install(Providers)
        T.truthy(again, "production actor adapter install is idempotent")
        T.equal(againReason, "already_installed",
            "duplicate installation returns stable reason")

        local aToB, aReason = Providers.ProjectExternalContext(
            records["npc-a"],
            records["npc-b"],
            {}
        )
        T.truthy(aToB, aReason or "managed NPC A projects")
        T.equal(aToB.actor.id, "npc-a", "managed NPC identity projects")
        T.equal(aToB.actor.disposition.aggression, 0.8,
            "aggression comes from canonical personality")
        T.equal(aToB.actor.disposition.confidence, 0.7,
            "bravery projects into generic confidence")
        T.equal(aToB.actor.disposition.empathy, 0.2,
            "compassion projects into generic empathy")
        T.equal(aToB.actor.condition.stress, 0.25,
            "normalized stress remains unit-scaled")
        T.equal(aToB.actor.condition.panic, 0.4,
            "0-100 panic projects into generic unit scale")
        T.equal(aToB.actor.condition.fatigue, 0.4,
            "needs project into generic actor condition")
        T.equal(aToB.actor.activity.currentTask, "Guard",
            "current behavior projects without mutation")
        T.truthy(aToB.actor.traits[1] ~= nil,
            "bounded traits project through common actor normalization")
        T.equal(aToB.relationship.state, "friendly",
            "directed personal relationship projects")
        T.equal(aToB.relationship.approval, 35,
            "directed approval projects")
        T.equal(aToB.relationship.factionRelation, "hostile",
            "directed faction relation projects")
        T.equal(aToB.knowledge.factRefs[1], factID,
            "known fact refs project from existing knowledge authority")
        T.equal(aToB.provenance.actor, "projecthoomans.managed_npc",
            "actor projection provenance is inspectable")

        local bToA, bReason = Providers.ProjectExternalContext(
            records["npc-b"],
            records["npc-a"],
            {}
        )
        T.truthy(bToA, bReason or "managed NPC B projects")
        T.equal(bToA.relationship.state, "guarded",
            "reverse relationship remains asymmetric")
        T.equal(bToA.relationship.approval, -15,
            "reverse approval remains asymmetric")
        T.equal(bToA.relationship.factionRelation, "fearful",
            "reverse faction relation remains asymmetric")

        local dead, deadReason = Providers.ProjectExternalContext(
            records["npc-dead"],
            records["npc-a"],
            {}
        )
        T.equal(dead, nil, "dead managed NPC fails closed")
        T.equal(deadReason, "actor_adapter_unavailable",
            "dead NPC cannot enter production scene adapter")

        local unmanaged = { id = "npc-unmanaged", alive = true }
        local missing, missingReason = Providers.ProjectExternalContext(
            unmanaged,
            records["npc-a"],
            {}
        )
        T.equal(missing, nil, "unregistered table does not masquerade as managed NPC")
        T.equal(missingReason, "actor_adapter_unavailable",
            "only canonical registry record can use production adapter")

        local scene, sceneReason = Scene.New({
            id = "scene.production.adapter",
            participants = {
                { id = "npc-a", actor = records["npc-a"] },
                { id = "npc-b", actor = records["npc-b"] },
            },
            perceived = true,
            distance = 8,
            topic = "FORMER_JOB",
        })
        T.truthy(scene, sceneReason or "real managed NPC records enter scene")
        local result, resultReason = scene:EmitSemanticAct({
            sourceID = "npc-a",
            responderID = "npc-b",
            intent = "SHARE_MEMORY",
            speechAct = "DISCLOSE",
            topic = "FORMER_JOB",
            factID = factID,
        })
        T.truthy(result, resultReason or "production-adapted NPC semantic turn resolves")
        T.equal(result.stimulus.source.actorID, "npc-a",
            "scene stimulus preserves managed source identity")
        T.equal(result.stimulus.targets[1], "npc-b",
            "scene stimulus preserves managed recipient identity")
        T.equal(result.interactionPlan.groundedFactRefs[1], factID,
            "scene remains grounded in projected knowledge")
        T.falsy(scene:Snapshot().transcriptStored,
            "production adapter introduces no transcript persistence")
    end)

    T.test("semantic_scene_runtime_adopters", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {
            RuntimeRole = {
                AllowsServerCode = function() return true end,
            },
        }

        local records = {}
        local spatialQueries = 0
        local deliveredPackets = {}
        local excursionListener
        local taskListeners = {}
        local testNow = 1000

        local function player(id, x)
            return {
                getOnlineID = function() return id end,
                getX = function() return x end,
                getY = function() return 10 end,
                getZ = function() return 0 end,
            }
        end

        local combatObserver = player(101, 10)
        local newsObserver = player(102, 500)
        local tripObserver = player(103, 900)

        local function record(id, x, factionID, bravery, sociability, facts)
            local value = {
                id = id,
                alive = true,
                x = x,
                y = 10,
                z = 0,
                affiliation = { factionID = factionID },
                personality = {
                    aggression = 0.25,
                    bravery = bravery or 0.5,
                    compassion = 0.5,
                    sociability = sociability or 0.5,
                    forgiveness = 0.5,
                },
                conditionStats = { stress = 0.1, panic = 5 },
                needs = { hunger = 0.1, thirst = 0.1, fatigue = 0.1 },
                social = { relationships = {} },
                knowledgeFactRefs = facts or {},
            }
            records[id] = value
            return value
        end

        local combatA = record("npc-combat-a", 10, "faction-red", 0.5, 0.5)
        local combatB = record("npc-combat-b", 11, "faction-red", 0.9, 0.5)
        local followerA = record("npc-follow-a", 50, "faction-follow-a", 0.5, 0.5)
        local followerB = record("npc-follow-b", 51, "faction-follow-b", 0.7, 0.5)
        local followerC = record("npc-follow-c", 52, "faction-follow-c", 0.6, 0.5)
        followerA.ownerOnlineID = 77
        followerB.ownerOnlineID = 77
        followerC.ownerOnlineID = 77
        local soloA = record("npc-solo-a", 80, "faction-solo", 0.5, 0.5)
        local raiderA = record("npc-raider-a", 130, "faction-raider", 0.8, 0.6)
        local raiderB = record("npc-raider-b", 131, "faction-raider", 0.7, 0.5)
        raiderA.npcType = "raider"
        raiderB.npcType = "raider"
        local newsFact = "wkg:death:scene-s6"
        local newsA = record(
            "npc-news-a", 500, "faction-blue", 0.5, 0.5, { newsFact }
        )
        local newsB = record("npc-news-b", 501, "faction-blue", 0.5, 0.9)
        local tripA = record("npc-trip-a", 900, "faction-green", 0.5, 0.5)
        local tripB = record("npc-trip-b", 901, "faction-green", 0.5, 0.5)

        local function hasFact(recordValue, factID)
            for _, value in ipairs(recordValue.knowledgeFactRefs or {}) do
                if value == factID then return true end
            end
            return false
        end

        PNC = {
            Registry = {
                Get = function(id)
                    return records[tostring(id or "")]
                end,
            },
            SpatialIndex = {
                QueryActors = function(x, _y, _radius)
                    spatialQueries = spatialQueries + 1
                    if x < 30 then
                        return {
                            npcs = { combatA, combatB },
                            players = { combatObserver },
                        }
                    end
                    if x < 65 then
                        return {
                            npcs = { followerA, followerB, followerC },
                            players = {},
                        }
                    end
                    if x < 100 then
                        return {
                            npcs = { soloA },
                            players = {},
                        }
                    end
                    if x < 200 then
                        return {
                            npcs = { raiderA, raiderB },
                            players = {},
                        }
                    end
                    if x < 800 then
                        return {
                            npcs = { newsA, newsB },
                            players = { newsObserver },
                        }
                    end
                    return {
                        npcs = { tripA, tripB },
                        players = { tripObserver },
                    }
                end,
            },
            Const = {
                CMD_SEMANTIC_SCENE_SPEECH = "SemanticSceneSpeech",
            },
            Network = {
                SendToPlayer = function(playerValue, command, payload)
                    deliveredPackets[#deliveredPackets + 1] = {
                        player = playerValue,
                        command = command,
                        payload = payload,
                    }
                    return true
                end,
            },
            Factions = {
                GetFactionID = function(recordValue)
                    return recordValue and recordValue.affiliation
                        and recordValue.affiliation.factionID or nil
                end,
                GetRelation = function()
                    return { state = "neutral" }
                end,
            },
            EntityRef = {
                ForNPC = function(id) return "npc:" .. tostring(id) end,
            },
            Relationships = {
                Get = function(observerID, targetKey)
                    local source = records[observerID]
                    return source and source.social
                        and source.social.relationships[targetKey] or nil
                end,
            },
            RelationshipGraph = {
                ResolveNPCPersonality = function(recordValue)
                    return recordValue.personality or {}
                end,
            },
            WorldKnowledge = {
                BuildConversationContext = function(recordValue)
                    return {
                        npcGossip = {
                            factRefs = recordValue.knowledgeFactRefs or {},
                            statements = {},
                        },
                    }
                end,
                Explain = function(recordValue, factID)
                    if hasFact(recordValue, factID) then
                        return {
                            factID = factID,
                            provenance = "faction",
                            confidence = 1,
                        }
                    end
                    return nil
                end,
            },
            Tasking = {
                Events = {
                    Subscribe = function(eventType, listener)
                        taskListeners[eventType] = listener
                        return true
                    end,
                },
            },
            CommunityExcursionService = {
                RegisterListener = function(listener)
                    excursionListener = listener
                    return true
                end,
                Get = function(factionID)
                    if factionID ~= "faction-green" then
                        return nil, "excursion_not_found"
                    end
                    return {
                        id = "excursion-s6",
                        state = "PREPARING",
                        revision = 1,
                        participants = { "npc-trip-a", "npc-trip-b" },
                    }
                end,
            },
        }

        local Opportunity = require
            "PNC/ConvoEngine/Interaction/Opportunity"
        local Runtime = require
            "PNC/ConvoEngine/Interaction/SceneRuntime"
        local Banter = require "PNC/ConvoEngine/CombatBanterArbiter"
        local Adopters = T.load(
            "ProjectHoomans",
            "server",
            "PNC/ConvoEngine/Interaction/SceneAdopters.lua"
        )

        local runtime = Runtime.ResetForTests({
            maxActiveScenes = 8,
            maxParticipants = 4,
            maxTurns = 8,
            clock = function() return testNow end,
        })
        Adopters.ResetForTests(runtime)
        Banter.ResetRuntime()

        local providerIDs = {}
        for _, item in ipairs(Opportunity.ListProviders()) do
            providerIDs[item.id] = true
        end
        T.truthy(providerIDs["projecthoomans.scene.combat_horde"],
            "combat horde production provider registered")
        T.truthy(providerIDs["projecthoomans.scene.grounded_news"],
            "grounded news production provider registered")
        T.truthy(providerIDs["projecthoomans.scene.community_excursion"],
            "community excursion production provider registered")
        T.equal(excursionListener, Adopters.OnExcursionChanged,
            "adopter hub registers through existing excursion listener API")
        T.equal(taskListeners.TASK_LEASE_CREATED, Adopters.OnTaskEvent,
            "task assignment social adopter uses existing Tasking listener API")
        T.equal(taskListeners.TASK_LEASE_RELEASED, Adopters.OnTaskEvent,
            "task completion social adopter uses existing Tasking listener API")

        local beforeCombatQueries = spatialQueries
        local combatAccepted, combat = Adopters.OnHordeTransition(combatA, {
            phase = "started",
            episodeID = "horde:episode:s6",
            eventID = "horde:event:s6",
            pressureBand = "horde",
            nearbyCount = 9,
            source = "perception",
            now = 1000,
            spatial = {
                targetKind = "zombie_group",
                targetRef = "horde:episode:s6",
                targetPositionSource = "combat_centroid",
                headingSource = "live_body",
                clockHour = 8,
                clockToken = "CLOCK_08",
                relativeSector8 = "REAR_LEFT",
                distance = 10,
                sameArea = false,
                freshnessMs = 0,
                presentationMode = "clock",
                presentationReason = "tactical_role:guard",
            },
        })
        T.truthy(combatAccepted, combat and combat.reason or "combat scene admitted")
        T.equal(spatialQueries - beforeCombatQueries, 1,
            "combat admission uses exactly one combined local actor query")
        T.equal(#combat.proposal.audience, 1,
            "nearby player is observer of NPC combat exchange")
        T.equal(#deliveredPackets, 2,
            "one resolved two-turn combat exchange fans out twice to observer")
        T.truthy(deliveredPackets[1].payload.observerOnly,
            "combat observer packet is presentation-only")
        T.equal(deliveredPackets[1].payload.sceneHandoff, nil,
            "combat observer gets no semantic response authority")
        T.equal(combat.proposal.providerID, "projecthoomans.scene.combat_horde",
            "combat event routes through generic Opportunity provider")
        T.equal(combat.initialResult.stimulus.type, "DANGER_CHANGED",
            "combat scene starts from canonical DANGER_CHANGED")
        T.equal(combat.initialResult.interactionPlan.behaviorID,
            "behavior.scene_horde_prompt",
            "first speaker uses generated horde prompt behavior")
        T.equal(combat.proposal.world.danger.spatial.clockToken, "CLOCK_08",
            "scene world receives canonical tactical spatial snapshot")
        T.contains(combat.initialResult.presentation.speech.fallback, "8 o'clock",
            "initial semantic scene warning is spatially grounded")
        T.equal(
            combat.initialResult.presentation.speech.tacticalSpatialPresentation.mode,
            "clock",
            "scene presentation records tactical clock mode"
        )
        T.equal(combat.finalResult.interactionPlan.behaviorID,
            "behavior.scene_horde_reply_brave",
            "brave teammate selects trait-sensitive engage reply")
        T.equal(combat.finalResult.stimulus.source.actorID, "npc-combat-a",
            "semantic continuation source is actual first speaker")
        T.equal(combat.finalResult.stimulus.targets[1], "npc-combat-b",
            "event continuation targets real teammate")
        T.equal(combat.finalResult.interactionPlan.dialogueAct, "PROPOSE_ENGAGE",
            "brave reply expresses engage proposal without mutating combat authority")

        local repeatAccepted, repeatReason = Adopters.OnHordeTransition(combatA, {
            phase = "escalated",
            episodeID = "horde:episode:s6",
            nearbyCount = 12,
            now = 1100,
        })
        T.falsy(repeatAccepted,
            "non-initial horde transition does not create another group scene")
        T.equal(repeatReason, "scene_horde_not_initial_transition",
            "horde scene start is episode-bounded")

        local beforePostCombatQueries = spatialQueries
        local postCombatAccepted, postCombat = Adopters.OnHordeTransition(combatA, {
            phase = "cleared",
            episodeID = "horde:episode:s6",
            eventID = "horde:event:s6",
            pressureBand = "few",
            nearbyCount = 1,
            source = "perception",
            now = 4000,
        })
        T.truthy(postCombatAccepted,
            postCombat and postCombat.reason or "post-combat social scene admitted")
        T.equal(spatialQueries - beforePostCombatQueries, 1,
            "post-combat social opportunity performs one bounded local cohort query")
        T.equal(postCombat.proposal.providerID,
            "projecthoomans.scene.social_director",
            "post-combat reaction uses generic Social Director")
        T.equal(postCombat.initialResult.interactionPlan.behaviorID,
            "behavior.scene_post_combat_clear",
            "cleared horde selects generated decompression behavior")
        T.equal(postCombat.initialResult.interactionPlan.dialogueAct, "INFORM",
            "post-combat line is presentation over authoritative cleared state")
        T.truthy(postCombat.socialConversation
            and #postCombat.socialConversation.steps >= 1,
            "post-combat line can receive actor-neutral NPC semantic reaction")

        Banter.ResetRuntime()
        local followerAccepted, followerScene = Adopters.OnHordeTransition(followerA, {
            phase = "started",
            episodeID = "horde:episode:follower-s6",
            eventID = "horde:event:follower-s6",
            pressureBand = "horde",
            nearbyCount = 7,
            source = "perception",
            now = 2000,
        })
        T.truthy(followerAccepted,
            followerScene and followerScene.reason
                or "same-owner followers form a combat conversation cohort")
        T.equal(#followerScene.proposal.participants, 3,
            "same-owner followers share one bounded multi-participant cohort")
        T.equal(followerScene.scene:Snapshot().participantCount, 3,
            "three followers remain one Scene rather than pairwise sub-scenes")

        local beforeTaskQueries = spatialQueries
        local taskListener = taskListeners.TASK_LEASE_CREATED
        local taskHandled, taskReason, taskScene = taskListener({
            npcId = "npc-follow-a", eventId = "task-event:s6", domain = "TaskLeaseService",
        }, {
            id = "task-event:s6",
            type = "TASK_LEASE_CREATED",
            source = "TaskLeaseService",
            npcId = "npc-follow-a",
            entityId = "lease:s6",
            revision = 1,
            cause = "assigned",
            payload = {
                taskId = "work:repair:s6",
                sourceDomain = "WorkTaskProvider",
                phase = "ASSIGNED",
            },
        })
        T.truthy(taskHandled, taskReason or "task event listener remains nonblocking")
        T.equal(spatialQueries - beforeTaskQueries, 1,
            "task social event performs one bounded teammate query")
        T.truthy(taskScene and taskScene.accepted,
            "task assignment can admit one social Scene")
        T.equal(taskScene.proposal.providerID, "projecthoomans.scene.social_director",
            "task coordination reuses generic Social Director")
        T.equal(taskScene.initialResult.interactionPlan.behaviorID,
            "behavior.scene_task_work_assigned",
            "task assignment resolves generated work-status behavior")
        T.equal(taskScene.initialResult.stimulus.semantic.modifiers.taskID,
            "work:repair:s6",
            "task dialogue reads authoritative event payload without owning task state")

        -- Assignment and completion intentionally share the WORK topic. Advance
        -- beyond the ambient topic cooldown before proving completion chatter.
        testNow = testNow + 13000
        local completionListener = taskListeners.TASK_LEASE_RELEASED
        local completionHandled, completionReason, completionScene = completionListener({
            npcId = "npc-follow-c", eventId = "task-complete:s6",
            domain = "TaskLeaseService",
        }, {
            id = "task-complete:s6",
            type = "TASK_LEASE_RELEASED",
            source = "TaskLeaseService",
            npcId = "npc-follow-c",
            entityId = "lease:complete:s6",
            revision = 2,
            cause = "complete",
            payload = {
                taskId = "work:haul:s6",
                sourceDomain = "WorkTaskProvider",
                phase = "DONE",
            },
        })
        T.truthy(completionHandled,
            completionReason or "completed work social event remains nonblocking")
        T.truthy(completionScene and completionScene.accepted,
            "completed work can admit a separate social Scene")
        T.equal(completionScene.initialResult.interactionPlan.behaviorID,
            "behavior.scene_task_work_completed",
            "completed work selects canonical generated completion behavior")
        T.equal(completionScene.proposal.providerID,
            "projecthoomans.scene.social_director",
            "task completion stays on the generic Social Director path")

        Banter.ResetRuntime()
        local soloAccepted, soloReason = Adopters.OnHordeTransition(soloA, {
            phase = "started",
            episodeID = "horde:episode:solo-s6",
            eventID = "horde:event:solo-s6",
            pressureBand = "horde",
            nearbyCount = 7,
            source = "perception",
            now = 3000,
        })
        T.falsy(soloAccepted,
            "solo combatant does not fabricate a second scene participant")
        T.equal(soloReason, "scene_horde_no_local_teammate",
            "solo cohort rejection is explicit and non-mutating")

        local raiderAccepted, raiderScene = Adopters.OnHordeTransition(raiderA, {
            phase = "cleared",
            episodeID = "horde:episode:raider-s6",
            eventID = "horde:event:raider-s6",
            pressureBand = "few",
            nearbyCount = 1,
            source = "perception",
            now = 5000,
        })
        T.truthy(raiderAccepted,
            raiderScene and raiderScene.reason
                or "raider teammates can converse without player participation")
        T.equal(#raiderScene.proposal.participants, 2,
            "raider social scene uses one bounded same-faction cohort")
        T.equal(#raiderScene.proposal.audience, 0,
            "raider conversation does not require a player observer")
        T.equal(raiderScene.proposal.providerID,
            "projecthoomans.scene.social_director",
            "hostile-role NPCs use the same generic social machinery")
        T.equal(raiderScene.initialResult.interactionPlan.behaviorID,
            "behavior.scene_post_combat_clear",
            "raider decompression uses the same generated semantic behavior")

        local beforeNewsQueries = spatialQueries
        local newsAccepted, news = Adopters.OnWorldKnowledgeFact({
            factID = newsFact,
            eventID = "death:event:s6",
            kind = "npc.death",
            factionID = "faction-blue",
            x = 500,
            y = 10,
            z = 0,
        })
        T.truthy(newsAccepted, news and news.reason or "grounded news scene admitted")
        T.equal(spatialQueries - beforeNewsQueries, 1,
            "grounded news admission uses exactly one combined local actor query")
        T.equal(#news.proposal.audience, 1,
            "nearby player can overhear grounded NPC news without joining scene")
        T.equal(news.proposal.providerID, "projecthoomans.scene.social_director",
            "known fact routes through generic Social Director provider")
        T.equal(news.initialResult.interactionPlan.behaviorID,
            "behavior.scene_grounded_news_share",
            "known fact produces generated grounded disclosure")
        T.equal(news.initialResult.interactionPlan.groundedFactRefs[1], newsFact,
            "initial disclosure remains grounded in real WorldKnowledge fact")
        local newsConversation = news.socialConversation
        T.truthy(newsConversation and #newsConversation.steps >= 1,
            "grounded news continues through actor-neutral NPC affordances")
        local newsStep = newsConversation.steps[1]
        T.equal(newsStep.mode, "emit",
            "listener selects one semantic reply instead of generic auto-continuation: "
                .. tostring(newsStep.reason))
        T.equal(newsStep.selected.providerID, "projecthoomans.generated_affordances",
            "listener reuses the same generated affordance provider as player choices")
        T.equal(newsStep.request.sourceID, "npc-news-b",
            "listener becomes semantic affordance source")
        T.equal(newsStep.request.responderID, "npc-news-a",
            "selected affordance returns to original knowledgeable speaker")
        T.equal(newsStep.request.factRefs[1], newsFact,
            "selected NPC semantic reply retains the disclosed grounded fact")
        T.truthy(newsStep.result.semanticHistoryEvent ~= nil,
            "selected NPC act is accepted into canonical Scene history")
        T.truthy(newsStep.terminal == true
            or newsStep.result.interactionPlan ~= nil,
            "addressee may answer or naturally remain silent after NPC reply")

        local unknownAccepted, unknownReason = Adopters.OnWorldKnowledgeFact({
            factID = "wkg:unknown:s6",
            eventID = "unknown:event:s6",
            kind = "npc.death",
            factionID = "faction-blue",
            x = 500,
            y = 10,
            z = 0,
        })
        T.falsy(unknownAccepted,
            "speaker cannot open grounded-news scene for unknown fact")
        T.equal(unknownReason, "scene_fact_no_local_pair",
            "unknown fact fails before semantic disclosure")

        local excursionAccepted, excursionReason = excursionListener({
            reason = "phase_changed",
            factionID = "faction-green",
            id = "excursion-s6",
            state = "PREPARING",
            revision = 1,
        })
        T.truthy(excursionAccepted,
            excursionReason or "excursion listener remains nonblocking")
        local excursion = Adopters.Manager():Snapshot().lastAdmission
        T.truthy(excursion and excursion.accepted,
            "real excursion listener admits a generic Scene opportunity")
        T.equal(excursion.providerID,
            "projecthoomans.scene.social_director",
            "excursion routes through Social Director on the same Opportunity manager")

        local runtimeSnapshot = runtime:Snapshot()
        T.truthy(runtimeSnapshot.metrics.admissionAccepted >= 3,
            "one global Scene Runtime admitted all three production domains")
        T.equal(Adopters.Manager():Snapshot().providers[1].id,
            "projecthoomans.scene.combat_horde",
            "provider ordering remains deterministic")

        local source = table.concat({
            T.read("ProjectHoomans", "server", "PNC/ConvoEngine/Interaction/SceneAdopters.lua"),
            T.read("ProjectHoomans", "server", "PNC/ConvoEngine/Interaction/SceneAdopters_Context.lua"),
            T.read("ProjectHoomans", "server", "PNC/ConvoEngine/Interaction/SceneAdopters_Providers.lua"),
            T.read("ProjectHoomans", "server", "PNC/ConvoEngine/Interaction/SceneAdopters_Triggers.lua"),
        }, "\n")
        T.falsy(string.find(source, "Events.OnTick", 1, true),
            "production adopter hub has no polling tick")
        T.falsy(string.find(source, "Registry.ForEachLive", 1, true),
            "production adopter hub never scans all live NPCs")
        T.falsy(string.find(source, "getZombieList", 1, true),
            "production adopter hub never scans global zombies")
        T.contains(source, "SpatialIndex",
            "combat/news admission reuses bounded spatial index")
        T.falsy(string.find(source, "ModData", 1, true),
            "production adopter hub owns no persistence")
        T.falsy(string.find(source, "PsychopatzSemantic.Parse", 1, true),
            "production adopter hub never reparses rendered dialogue")
    end)

    T.test("semantic_scene_runtime_audience", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local sent = {}
        PNC = {
            Const = {
                CMD_SEMANTIC_SCENE_SPEECH = "SemanticSceneSpeech",
            },
            Network = {
                SendToPlayer = function(player, command, payload)
                    sent[#sent + 1] = {
                        player = player,
                        command = command,
                        payload = payload,
                    }
                    return true
                end,
            },
        }

        local Providers = require "PNC/ConvoEngine/Interaction/Providers"
        local Catalog = require "PNC/ConvoEngine/Interaction/Catalog"
        local Runtime = require "PNC/ConvoEngine/Interaction/SceneRuntime"
        local Transport = require "PNC/ConvoEngine/Interaction/SceneTransport"
        local Affordances = require
            "PNC/ConvoEngine/Suggestions/GeneratedAffordanceProvider"

        Catalog.ResetDraftOverlay()

        local function projection(id, sociability)
            return {
                actor = Providers.NormalizeActor({
                    id = id,
                    capabilities = {
                        speech = true,
                        emote = true,
                        movement = true,
                    },
                    disposition = {
                        aggression = 0.2,
                        confidence = 0.5,
                        forgiveness = 0.5,
                        sociability = sociability or 0.5,
                        empathy = 0.5,
                        riskTolerance = 0.5,
                    },
                    condition = { panic = 0, stress = 0 },
                    activity = { currentTask = "idle", idle = true },
                }, "s4.test"),
                relationship = Providers.NormalizeRelationship({
                    state = "neutral",
                    familiarity = 3,
                    approval = 0,
                    respect = 0,
                }, "s4.test"),
                knowledge = Providers.NormalizeKnowledge({
                    available = true,
                    factRefs = {},
                }, "s4.test"),
                evidence = {
                    schemaVersion = 1,
                    rows = {},
                    providers = {},
                    truncated = false,
                    matched = 0,
                },
                provenance = {
                    actor = "s4.test",
                    relationship = "s4.test",
                    knowledge = "s4.test",
                },
            }
        end

        local function register(spec)
            local ok, value = Catalog.Behaviors.RegisterDraft(spec)
            T.truthy(ok, value or ("register " .. tostring(spec.id)))
        end

        register({
            id = "behavior.s4.player_prompt",
            owner = "S4Test",
            act = "INFORM",
            mode = "one_shot",
            stimuli = { "NPC_SEMANTIC_ACT" },
            requiredCapabilities = { "speech" },
            outputs = {
                speech = {
                    dialogueAct = "INFORM",
                    contentTemplateID = "social.acknowledged",
                },
            },
            continuation = {
                mode = "emit",
                target = "source",
                expectedResponse = "ACK_OR_FOLLOWUP",
            },
            when = {
                path = "stimulus.semantic.intent",
                op = "eq",
                value = "S4_PLAYER_PROMPT",
            },
            baseRelevance = 1,
            modifiers = {},
        })

        register({
            id = "behavior.s4.player_ack",
            owner = "S4Test",
            act = "ACKNOWLEDGE",
            mode = "one_shot",
            stimuli = { "NPC_SEMANTIC_ACT" },
            requiredCapabilities = { "speech" },
            outputs = {
                speech = {
                    dialogueAct = "ACKNOWLEDGE",
                    contentTemplateID = "social.acknowledged",
                },
            },
            continuation = {
                mode = "terminate",
            },
            when = {
                path = "stimulus.semantic.intent",
                op = "eq",
                value = "ACKNOWLEDGE",
            },
            baseRelevance = 1,
            modifiers = {},
        })

        local runtime = Runtime.New({
            maxActiveScenes = 4,
            maxParticipants = 4,
            maxTurns = 6,
            clock = function() return 1000 end,
        })

        local scene, sceneID = runtime:Open({
            id = "scene:s4:player",
            participants = {
                {
                    id = "player-one",
                    kind = "player",
                    isPlayer = true,
                    projection = projection("player-one", 0.5),
                },
                {
                    id = "npc-a",
                    kind = "npc",
                    projection = projection("npc-a", 0.8),
                },
            },
            playerParticipant = true,
            perceived = true,
            distance = 4,
            ttlMs = 10000,
            topic = "SCENE_TEST",
        })
        T.truthy(scene, sceneID or "player scene opens")

        local first, firstReason = scene:EmitSemanticAct({
            sourceID = "player-one",
            responderID = "npc-a",
            intent = "S4_PLAYER_PROMPT",
            speechAct = "QUESTION",
            topic = "SCENE_TEST",
        })
        T.truthy(first, firstReason or "NPC response resolves once")
        T.truthy(first.presentation and first.presentation.speech,
            "resolved scene turn has already-selected NPC speech")
        T.equal(first.continuation.mode, "wait",
            "continuation aimed at player becomes an external wait")
        T.equal(first.continuation.reason, "player_input_required",
            "player is never auto-answered")

        local recipient = T.truthy(Transport.BuildPacket(scene, first, {
            actorID = "player-one",
            role = "recipient",
        }))
        T.equal(recipient.audienceRole, "recipient",
            "addressed player is semantic recipient")
        T.falsy(recipient.observerOnly,
            "addressed player is not observer-only")
        T.truthy(recipient.interaction,
            "addressed player receives existing lifecycle envelope")
        T.truthy(recipient.sceneHandoff,
            "addressed player receives bounded Scene resume token")
        T.equal(recipient.sceneHandoff.expectedSceneSequence,
            first.semanticHistoryEvent.sequence,
            "resume token is tied to exact semantic turn")
        T.truthy(recipient.responsePlan,
            "addressed player receives selected semantic response plan")

        local observer = T.truthy(Transport.BuildPacket(scene, first, {
            actorID = "player-observer",
            role = "observer",
        }))
        T.equal(observer.audienceRole, "observer",
            "nearby nonparticipant remains observer")
        T.truthy(observer.observerOnly,
            "observer packet is explicitly presentation-only")
        T.equal(observer.text, recipient.text,
            "observer sees same already-selected line")
        T.equal(observer.eventID, recipient.eventID,
            "fanout reuses one semantic turn/event identity")
        T.equal(observer.interaction, nil,
            "observer receives no player lifecycle envelope")
        T.equal(observer.sceneHandoff, nil,
            "observer receives no Scene resume token")
        T.equal(observer.responsePlan, nil,
            "observer receives no response plan")
        T.equal(#observer.offerIDs, 0,
            "observer receives zero player response offers")

        local candidates = Affordances.collect({
            sceneResponsePlan = recipient.responsePlan,
        })
        T.truthy(#candidates > 0,
            "addressed Scene response plan drives existing generated affordances")
        local strategies = {}
        for _, row in ipairs(candidates) do
            strategies[row.strategy] = true
        end
        T.truthy(strategies.ACKNOWLEDGE or strategies.ASK_FOLLOWUP,
            "scene INFORM response produces ordinary player continuation choices")

        sent = {}
        local audience = {
            { player = { id = "p1" }, actorID = "player-one", role = "recipient" },
        }
        for index = 2, 12 do
            audience[#audience + 1] = {
                player = { id = "p" .. tostring(index) },
                actorID = "observer-" .. tostring(index),
                role = "observer",
            }
        end
        local delivered, deliveryReason = Transport.Deliver(
            scene, first, audience
        )
        T.equal(delivered, 8,
            "multiplayer/local Scene audience fanout is hard-capped at eight")
        T.equal(deliveryReason, "delivered", "bounded fanout reports delivery")
        T.equal(#sent, 8, "transport performs exactly one send per admitted listener")
        for index = 1, #sent do
            T.equal(sent[index].command, "SemanticSceneSpeech",
                "all audience packets use one bounded Scene speech command")
            T.equal(sent[index].payload.eventID, recipient.eventID,
                "fanout never reruns semantic selection per observer")
        end

        local wrong, wrongReason = runtime:ResumePlayer(
            sceneID, "observer-2", first.semanticHistoryEvent.sequence, {
                intent = "ACKNOWLEDGE",
                speechAct = "ACKNOWLEDGE",
            }
        )
        T.equal(wrong, nil, "observer cannot resume addressed Scene")
        T.equal(wrongReason, "scene_player_not_participant",
            "observer rejection reason is explicit")

        local stale, staleReason = runtime:ResumePlayer(
            sceneID, "player-one", first.semanticHistoryEvent.sequence - 1, {
                intent = "ACKNOWLEDGE",
                speechAct = "ACKNOWLEDGE",
            }
        )
        T.equal(stale, nil, "stale player response cannot resume Scene")
        T.equal(staleReason, "scene_player_response_stale",
            "stale response rejection reason is explicit")

        local action, actionReason = runtime:ResumePlayer(
            sceneID, "player-one", first.semanticHistoryEvent.sequence, {
                intent = "REQUEST",
                speechAct = "REQUEST",
                action = "FOLLOW",
            }
        )
        T.equal(action, nil, "Scene response lane cannot execute gameplay action")
        T.equal(actionReason, "scene_player_action_unsupported",
            "gameplay action rejection is explicit")

        local resumed, resumedReason = runtime:ResumePlayer(
            sceneID, "player-one", first.semanticHistoryEvent.sequence, {
                intent = "ACKNOWLEDGE",
                speechAct = "ACKNOWLEDGE",
                topic = "SCENE_TEST",
            }
        )
        T.truthy(resumed, resumedReason or "canonical player semantic response resumes")
        T.equal(resumed.stimulus.source.actorID, "player-one",
            "resumed Scene preserves player semantic source")
        T.equal(resumed.stimulus.targets[1], "npc-a",
            "resumed Scene preserves NPC semantic recipient")
        T.equal(resumed.interactionPlan.behaviorID, "behavior.s4.player_ack",
            "waiting Scene uses shared Director for player response")
        T.equal(resumed.continuation.mode, "terminate",
            "NPC acknowledgement can semantically terminate Scene")

        local transportSource = T.read(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Interaction/SceneTransport.lua"
        )
        local clientSource = T.read(
            "ProjectHoomans", "client",
            "PNC/Conversation/PNC_SemanticInteractionScenePresentation.lua"
        )
        local handoffSource = T.read(
            "ProjectHoomans", "client",
            "PNC/ConvoEngine/Dialogue/Input_SceneHandoff.lua"
        )
        local ambientSource = T.read(
            "ProjectHoomans", "client",
            "PNC/Commands/PNC_CompanionCommandPresentation.lua"
        )
        T.falsy(string.find(transportSource, "InteractionDirector", 1, true),
            "audience transport never reruns InteractionDirector")
        T.falsy(string.find(transportSource, "PsychopatzSemantic.Parse", 1, true),
            "audience transport never reparses speech")
        T.contains(clientSource, "PNC_SemanticSpeechPresentation",
            "client Scene speech reuses canonical semantic speech presentation")
        T.contains(handoffSource, "Suggestions.FrameToIR",
            "player Scene choice reuses canonical semantic-click IR conversion")
        T.contains(ambientSource, "context.observerOnly ~= true",
            "observer-only Scene speech cannot synthesize player interaction")

        Catalog.ResetDraftOverlay()
    end)
end)

return T.finish("semantics_convo_engine.semantics_convo_engine_hotel")
