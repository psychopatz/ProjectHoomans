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
            ConvoEngine = {},
            Core = { IsAuthority = function() return true end },
        }

        T.load(
            "ProjectHoomans",
            "server",
            "PNC/ConvoEngine/PNC_SemanticTaskRuntime.lua"
        )
        local Service = PNC.ConvoEngine.InventoryQueryService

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

        PNC = { ConvoEngine = {} }
        T.load(
            "ProjectHoomans",
            "server",
            "PNC/ConvoEngine/Inventory/PNC_SemanticItemSelector.lua"
        )
        local Selector = PNC.ConvoEngine.ItemSelector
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
        PNC = { ConvoEngine = {} }

        local Result = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticLLMResult.lua"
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
        local originalInputClass = PsychopatzConversationMsgInput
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
        require("tests.dialogue_test_loader").loadAll()
        PNC.ConvoEngine = PNC.ConvoEngine or {}
        PNC.Client = {
            RequestSemanticSocialInteraction = function()
                return true, nil, { accepted = true, status = "dispatched" }
            end,
        }
        PsychopatzConversationMsgInput = {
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
            "shared",
            "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticCatalog.lua"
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
            "PNC/ConvoEngine/PNC_SemanticGiftLifecycle.lua"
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
        T.truthy(#queued >= 1, "local greeting queues its response plan")
        T.truthy(type(queued[1].payload.fallback) == "string" and queued[1].payload.fallback ~= "",
            "greeting produces readable fallback text")
        T.equal(queued[1].payload.text, queued[1].payload.fallback,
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
        T.equal(queued[#queued].payload.fallback, "It's 1:30 PM.",
            "time question uses the live local clock snapshot")
        T.equal(view.session.semanticDialogueState.currentTopic, "time",
            "time question updates the current topic")

        local dayAccepted = Input.Submit(view, "what day is it")
        T.equal(dayAccepted, true, "calendar question is accepted locally")
        T.equal(queued[#queued].payload.fallback, "It's day 2.",
            "calendar question uses the live world day snapshot")
        T.equal(view.session.semanticDialogueState.currentTopic, "time",
            "calendar question remains in the time topic")

        local weatherAccepted = Input.Submit(view, "is it raining")
        T.equal(weatherAccepted, true, "weather question is accepted locally")
        T.equal(queued[#queued].payload.fallback,
            "It's raining right now.",
            "weather question uses the live climate snapshot")
        T.equal(view.session.semanticDialogueState.currentTopic, "weather",
            "weather question updates the current topic")

        local activityAccepted = Input.Submit(view, "what are you doing")
        T.equal(activityAccepted, true, "activity question is accepted locally")
        T.truthy(string.find(string.lower(queued[#queued].payload.fallback or ""),
            "fishing", 1, true),
            "activity question uses the NPC's current behavior projection")
        T.equal(view.session.semanticDialogueState.currentTopic, "activity",
            "activity question updates the current topic")

        local wellbeingAccepted = Input.Submit(view, "are you okay")
        T.equal(wellbeingAccepted, true, "wellbeing question is accepted locally")
        T.truthy(string.find(string.lower(queued[#queued].payload.fallback or ""),
            "water", 1, true),
            "wellbeing response uses bounded NPC need pressure")
        T.equal(view.session.semanticDialogueState.currentTopic, "wellbeing",
            "wellbeing question updates the current topic")

        providerReady = false
        local offlineGreetingAccepted = Input.Submit(view, "hello there")
        T.equal(offlineGreetingAccepted, true,
            "greeting remains local when the provider is disabled")
        local offlineGreetingPayload = queued[#queued].payload
        T.truthy(type(offlineGreetingPayload.fallback) == "string"
            and offlineGreetingPayload.fallback ~= "",
            "provider-disabled greeting still uses the bounded local response pool")
        T.truthy(type(offlineGreetingPayload.semanticTemplateID) == "string"
            and offlineGreetingPayload.semanticTemplateID ~= "",
            "provider-disabled greeting retains canonical semantic template provenance")
        T.truthy(tostring(offlineGreetingPayload.text or "") ~= "",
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
        T.equal(view.lastSemanticDialogueResult.decision.branch, "ASK_CLARIFICATION",
            "provider-disabled ambiguity selects the deterministic clarification branch")
        T.truthy(type(queued[#queued].payload.fallback) == "string"
            and queued[#queued].payload.fallback ~= "",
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
        local pendingConsent = PNC.ConvoEngine.GiftLifecycle.PendingOfferConsent(
            session, nil, nil, nil)
        T.equal(pendingConsent.query, "apple",
            "a concrete spoken offer stages its item for the consent turn")
        T.equal(pendingConsent.candidates[1].npcID, "npc-alice",
            "the pending offer is bound to the NPC who asked for it")

        view.spec.context.entry.snapshot.needs.hunger = 0.10
        local declinedOffer = Input.Submit(view, "who wants an apple")
        T.equal(declinedOffer, true, "a non-hungry NPC can decline locally")
        T.truthy(string.find(string.lower(queued[#queued].payload.fallback or ""),
            "no thanks", 1, true),
            "offer response changes with the NPC's current need state")
        T.equal(PNC.ConvoEngine.GiftLifecycle.PendingOfferConsent(session), nil,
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
        PsychopatzConversationMsgInput = originalInputClass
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
            ConvoEngine = {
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
            "PNC/ConvoEngine/PNC_SemanticLocationObservation.lua"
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

        PNC = { ConvoEngine = {} }
        local Adapter = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticMarketSenseAdapter.lua"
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
            "shared",
            "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticCatalog.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticConsumptionCatalog.lua"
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
            "PNC/ConvoEngine/Inventory/PNC_SemanticItemSelector.lua"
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
        local Session = T.load("PsychopatzCore", "client",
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
        require("tests.dialogue_test_loader").loadAll()
        PNC.ConvoEngine = PNC.ConvoEngine or {}

        local Semantic = T.load(
            "PsychopatzCore",
            "shared",
            "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic.lua"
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
            "ph_ack_default",
            "subject-change navigation selects a semantic response")
        T.truthy(type(decision.response.fallback) == "string" and decision.response.fallback ~= "",
            "subject-change navigation has visible acknowledgement copy")
    end)

    T.test("semantic_player_emote_realization", function()
        -- uses shared kernel T
        local SHARED = T.path("ProjectHoomans", "shared", "")
        local CLIENT = T.path("ProjectHoomans", "client", "")
        T.addPackagePaths()
        require("tests.dialogue_test_loader").loadAll()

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
        T.equal(queued[1].speechEventID, "ph_em_hi",
            "player emote is queued by its semantic realization identity")
        T.equal(queued[1].options.semanticRealization.responsePlanID,
            "semantic.emote.player",
            "queued player emote carries the semantic response plan")
        T.equal(queued[1].options.semanticRealization.realizationFamily,
            "emote_player",
            "queued player emote carries the semantic realization family")
        T.equal(queued[1].options.semanticRealization.realizationID,
            "ph_em_hi",
            "queued player emote carries the gesture realization identity")
        T.equal(executed.emoteID, "wavehi",
            "player emote gameplay request keeps the canonical gesture")
        T.equal(executed.context.responsePlanID, "semantic.emote.player",
            "player emote dispatch carries the semantic response plan")
        T.equal(executed.context.realizationFamily, "emote_player",
            "player emote dispatch carries the semantic realization family")
        T.equal(executed.context.realizationID, "ph_em_hi",
            "player emote dispatch carries the gesture realization identity")
    end)

    T.test("semantic_provider", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        PNC = {}
        require("tests.dialogue_test_loader").loadAll()

        local Semantic = T.load(
            "PsychopatzCore",
            "shared",
            "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic.lua"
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
        require("tests.dialogue_test_loader").loadAll()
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
        require("tests.dialogue_test_loader").loadAll()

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
        T.equal(first.realizationID, "ph_cr_default",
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

        representative("greeting", "actor.opening.lead", function()
            return Authority.Resolve({
                poolID = "actor.opening.lead",
                responsePlanID = "actor.opening.lead",
                realizationFamily = "actor.opening.lead",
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
        T.equal(playerEmote.realizationID, "ph_em_hi_u",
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
            "ph_cr_camp_rej",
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
            ConvoEngine = {},
        }

        T.load(
            "ProjectHoomans",
            "server",
            "PNC/ConvoEngine/PNC_SemanticWorldTargetResolver.lua"
        )
        local Resolver = PNC.ConvoEngine.WorldTargetResolver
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
        require("tests.dialogue_test_loader").loadAll()

        local Semantic = T.load(
            "PsychopatzCore",
            "shared",
            "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic.lua"
        )
        T.load("PsychopatzCore", "shared", "PsychopatzCore/ConvoEngine/DialogueState.lua")
        T.load("PsychopatzCore", "shared", "PsychopatzCore/ConvoEngine/DialogueRouter.lua")
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticCatalog.lua"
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
        require("tests.dialogue_test_loader").loadAll()

        local default = Catalog.Select(
            "actor.opening.lead",
            { npcID = "mara", worldContext = {} },
            "default"
        )
        T.truthy(default and type(default.templateID) == "string" and default.templateID ~= "",
            "response catalog exposes the stable greeting template id")
        T.truthy(type(default.fallback) == "string" and default.fallback ~= "",
            "response catalog uses the safe default greeting")

        local friendly = Catalog.Select(
            "actor.opening.lead",
            {
                npcID = "mara",
                stance = "positive",
                dialogueSituation = { social = { style = "friendly" } },
            },
            "friendly"
        )
        T.truthy(friendly and type(friendly.templateID) == "string" and friendly.templateID ~= "",
            "response pools can branch on projected NPC social style")

        local dawn = Catalog.Select(
            "actor.opening.lead",
            {
                npcID = "mara",
                worldContext = { timeBand = "dawn" },
            },
            "dawn"
        )
        T.truthy(dawn and type(dawn.templateID) == "string" and dawn.templateID ~= "",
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
        T.equal(navigation.templateID, "ph_ack_default",
            "semantic navigation uses its dedicated acknowledgement response")
        T.truthy(type(navigation.fallback) == "string" and navigation.fallback ~= "",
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
        T.equal(whatsUp.id, "qa_wu_def",
            "what's up uses a bounded conversational variant")
        T.falsy(whatsUp.fallback == "Let me think about that.",
            "what's up does not use the generic question fallback")

        local rainyWhatsUp = Catalog.Select(
            "semantic.question.whats_up",
            {
                npcID = "mara",
                subject = "CONVERSATION_TOPIC",
                raining = true,
                worldContext = { weather = { raining = true } },
            },
            "rainy_whats_up"
        )
        T.equal(rainyWhatsUp.id, "qa_wu_rain",
            "what's up can use current weather as grounded context")

        local assaulted = Catalog.Select(
            "semantic.combat.assault.react",
            { npcID = "mara", combatReactionStyle = "aggressive" },
            "player_assaulted"
        )
        T.equal(assaulted.templateID, "ph_ca_default",
            "player assault reaction selects the semantic assault family")
        T.truthy(type(assaulted.fallback) == "string" and assaulted.fallback ~= "",
            "player assault reaction keeps readable fallback text")

        T.falsy(Catalog.Select("missing_pool", {}, "missing"),
            "missing pools fail safely")
    end)

end)

return T.finish("semantics_convo_engine.semantics_convo_engine_hotel")
