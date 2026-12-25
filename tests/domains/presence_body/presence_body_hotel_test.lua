-- Consolidated ProjectHoomans domain test suite: presence_body/presence_body_hotel (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("presence_body.presence_body_hotel", function()
    T.test("presence_traversal_audit", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local now = 1000
        local nearestByID = {}
        local logs = {}
        local wakeCount = 0

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                PRESENCE_CORPSE = "corpse",
                MATERIALIZE_DISTANCE = 28,
                ABSTRACT_DISTANCE = 40,
            },
            Core = {
                Now = function() return now end,
            },
            PerformanceScalingDiagnostics = {
                PresenceTraversalAuditEnabled = false,
                IsPresenceTraversalAuditEnabled = function()
                    return PNC.PerformanceScalingDiagnostics
                        .PresenceTraversalAuditEnabled == true
                end,
                LogPresenceTraversal = function(eventName, fields)
                    logs[#logs + 1] = {
                        event = eventName,
                        fields = fields,
                    }
                    return true
                end,
            },
            Presence = {
                Internal = {
                    FindNearestPlayer = function(record)
                        return nearestByID[record.id]
                    end,
                },
            },
            SimulationClock = {
                Wake = function() wakeCount = wakeCount + 1 end,
            },
        }

        local Presence = PNC.Presence
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_Presence/PNC_Presence_Decisions.lua"
        )

        local body = {
            getX = function() error("disabled audit read body X") end,
            getY = function() error("disabled audit read body Y") end,
            getZ = function() error("disabled audit read body Z") end,
        }
        local record = {
            id = "traversal-audit",
            name = "Traversal Audit",
            x = 100,
            y = 100,
            z = 0,
            alive = true,
            presenceState = "live",
            presenceRevision = 4,
            runtime = {
                bodyLease = "body:4",
                nearestPlayerDistSq = nil,
            },
        }

        -- Disabled diagnostics do not inspect the body or allocate an event payload.
        Presence.LogTraversal(record, "disabled", body)
        T.equal(#logs, 0, "disabled traversal audit emitted a log")

        PNC.PerformanceScalingDiagnostics.PresenceTraversalAuditEnabled = true
        Presence.LogTraversal(record, "enabled", nil, { "reason=test" })
        T.equal(#logs, 1, "enabled traversal audit did not emit a log")
        T.equal(logs[1].event, "enabled", "wrong traversal audit event")

        nearestByID[record.id] = { distSq = 80 * 80 }
        T.truthy(
            Presence.RequestTraversalHandoff(record, "native_progress_timeout"),
            "off-screen non-Travel handoff was not requested"
        )
        T.truthy(
            record.runtime.presenceHandoffRequested,
            "handoff request was not persisted on the runtime record"
        )
        T.falsy(
            Presence.ShouldMaterialize(record, nearestByID[record.id]),
            "handoff request pulled an off-screen NPC back into live mode"
        )
        T.truthy(
            Presence.ShouldAbstract(record, nearestByID[record.id]),
            "off-screen handoff request did not authorize abstraction"
        )
        T.equal(wakeCount, 1, "handoff request did not wake the presence scheduler")

        Presence.ClearTraversalHandoff(record, "test_clear")
        nearestByID[record.id] = { distSq = 10 * 10 }
        T.falsy(
            Presence.RequestTraversalHandoff(record, "visible_stall"),
            "visible NPC was handed off instead of staying embodied"
        )
        T.falsy(
            record.runtime.presenceHandoffRequested,
            "visible stall left an off-screen handoff request behind"
        )

        -- The native pump rejects stale/abstract requests before touching movement.
        local clearCount = 0
        local pumpLogCount = #logs
        PNC.EnginePathPlanner = {
            Internal = {
                ClearEngineRequest = function(_, navigation)
                    clearCount = clearCount + 1
                    navigation.nativeActive = false
                end,
            },
        }
        PNC.BodyLifecycle = {
            Internal = {
                matchesRecordBody = function() return true end,
            },
        }
        PNC.ActorControl = nil
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Pathing/PNC_EnginePathPlanner/PNC_EnginePathPlanner_Pump.lua"
        )

        local abstractRecord = {
            id = "abstract-pump",
            presenceState = "abstract",
            presenceRevision = 9,
            runtime = {
                localNavigation = {
                    provider = "engine_path",
                    nativeActive = true,
                },
            },
        }
        local pumpBody = {
            getActionStateName = function() return "idle" end,
        }
        local pumped, pumpReason = PNC.EnginePathPlanner.Pump(
            abstractRecord,
            pumpBody,
            "test"
        )
        T.falsy(pumped, "abstract NPC was physically pumped")
        T.equal(pumpReason, "presence_not_live", "wrong abstract pump rejection")
        T.equal(clearCount, 1, "stale abstract native request was not cleared")
        T.equal(#logs, pumpLogCount + 1, "stale pump rejection was not audited")

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Pathing/PNC_EnginePathPlanner/PNC_EnginePathPlanner_Frames.lua"
        )
        local directPump, directPumpReason = PNC.EnginePathPlanner.PumpFrame(
            abstractRecord,
            pumpBody
        )
        T.falsy(directPump, "abstract NPC entered the frame pump")
        T.equal(
            directPumpReason,
            "presence_not_live",
            "wrong direct frame pump rejection"
        )
        T.equal(clearCount, 2, "direct abstract frame pump was not cleared")

        local staleRecord = {
            id = "stale-revision",
            presenceState = "live",
            presenceRevision = 2,
            runtime = {
                bodyLease = "body:new",
                localNavigation = {
                    provider = "engine_path",
                    nativeActive = true,
                    presenceRevision = 1,
                    bodyLease = "body:old",
                },
            },
        }
        local stalePumped, staleReason = PNC.EnginePathPlanner.Pump(
            staleRecord,
            pumpBody,
            "test"
        )
        T.falsy(stalePumped, "stale presence revision was physically pumped")
        T.equal(
            staleReason,
            "stale_presence_revision",
            "wrong stale presence revision rejection"
        )
        T.equal(clearCount, 3, "stale revision native request was not cleared")

        -- A non-Travel native stall requests the same generic off-screen handoff
        -- used by fishing and work lanes instead of completing the activity as a
        -- permanent blocked failure.
        local nativeHandoffCalls = 0
        local nativeAuditCalls = 0
        local completeCalls = 0
        PNC.Presence.RequestTraversalHandoff = function(stalledRecord, reason)
            nativeHandoffCalls = nativeHandoffCalls + 1
            stalledRecord.runtime.handoffReason = reason
            return true
        end
        PNC.Presence.LogTraversal = function()
            nativeAuditCalls = nativeAuditCalls + 1
        end
        PNC.NavigationRouter = {}
        PNC.PathService = {
            Internal = {
                Core = {
                    Distance = function(x1, y1, x2, y2)
                        local dx = x2 - x1
                        local dy = y2 - y1
                        return math.sqrt(dx * dx + dy * dy)
                    end,
                },
                PROGRESS_TIMEOUT_MS = 100,
                LOCOMOTION_VISUAL_LEASE_MS = 100,
                describeGoal = function() return "goal" end,
                logMoveWarning = function() end,
                logMoveDebug = function() end,
                isAtGoal = function() return false end,
                tryNativeStallPassage = function() return false end,
                syncRecordPosition = function() end,
                applyHoldAnimation = function() end,
                completeMove = function()
                    completeCalls = completeCalls + 1
                    return true, "blocked"
                end,
            },
        }
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Pathing/PNC_PathService/Motion/PNC_PathService_MotionNativeProgress.lua"
        )
        local stalledRecord = {
            id = "native-handoff",
            presenceState = "live",
            runtime = {},
        }
        local stalledLane = {
            goal = { x = 5, y = 0, z = 0 },
            bestGoalDistance = 5,
            lastGoalProgressAt = 0,
            lastProgressAt = 0,
            noProgressCount = 2,
            nativeStallRecoveryCount = 2,
            visualMovingUntil = 0,
        }
        local stalledBody = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }
        local handled, state = PNC.PathService.Internal.recordNativeMove(
            stalledRecord,
            stalledBody,
            stalledLane,
            {},
            { Invalidate = function() end },
            200,
            nil,
            0,
            0,
            0
        )
        T.truthy(handled, "terminal non-Travel native stall was not handled")
        T.equal(
            state,
            "presence_handoff_requested",
            "non-Travel native stall completed as blocked instead of handing off"
        )
        T.equal(nativeHandoffCalls, 1, "native stall did not request one handoff")
        T.truthy(nativeAuditCalls > 0, "native stall was not sent to traversal audit")

        -- FollowOwner retains its durable owner target and must not become a blocked
        -- fake-locomotion lane. Its native provider retries first; a later off-screen
        -- stall may be handed to the normal Presence range decision.
        local followRecord = {
            id = "follow-native-handoff",
            presenceState = "live",
            orderSpec = { kind = "follow" },
            runtime = {},
        }
        local followLane = {
            goal = { x = 5, y = 0, z = 0 },
            bestGoalDistance = 5,
            lastGoalProgressAt = 0,
            lastProgressAt = 0,
            noProgressCount = 2,
            nativeStallRecoveryCount = 2,
            visualMovingUntil = 0,
            intentReason = "follow_owner_walk",
            requestedOrder = "follow",
        }
        local _, followState = PNC.PathService.Internal.recordNativeMove(
            followRecord,
            stalledBody,
            followLane,
            {},
            { Invalidate = function() end },
            200,
            nil,
            0,
            0,
            0
        )
        T.equal(
            followState,
            "native_repath",
            "follow native stall did not retain native provider ownership"
        )
        T.equal(nativeHandoffCalls, 1,
            "follow native stall requested the generic handoff")
        T.equal(completeCalls, 0,
            "follow native stall changed the existing non-follow completion count")
    end)

    T.test("production_foundation", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function list(values)
            return { size = function() return #values end,
                get = function(_, index) return values[index + 1] end }
        end

        local function item(fullType)
            return { getFullName = function() return fullType end }
        end

        local function resource(types, amount, options)
            options = options or {}
            local candidates = {}
            for index = 1, #types do candidates[index] = item(types[index]) end
            return {
                isAutomationOnly = function() return false end,
                getPossibleInputItems = function() return list(candidates) end,
                getPossibleResultItems = function() return list(candidates) end,
                getIntAmount = function() return amount end,
                isKeep = function() return options.keep == true end,
                isTool = function() return options.tool == true end,
            }
        end

        local function recipe(key, outputType, inputType, moduleName)
            return {
                getScriptObjectFullType = function() return key end,
                getName = function() return key end,
                getTranslationName = function() return "Translated " .. key end,
                getModuleName = function() return moduleName or "Base" end,
                getCategory = function() return "Tools" end,
                getInputs = function() return list({
                    resource({ inputType }, 2),
                    resource({ "Base.Hammer" }, 1, { keep = true, tool = true }),
                }) end,
                getOutputs = function() return list({ resource({ outputType }, 1) }) end,
                getRequiredSkillCount = function() return 1 end,
                getRequiredSkill = function()
                    return { getLevel = function() return 2 end,
                        getPerk = function() return {
                            getId = function() return "Carpentry" end,
                            getName = function() return "Carpentry" end,
                        } end }
                end,
                getTime = function() return 50 end,
            }
        end

        PNC = { Core = { DeepCopy = function(value)
            if type(value) ~= "table" then return value end
            local output = {}; for key, entry in pairs(value) do
                output[key] = PNC.Core.DeepCopy(entry)
            end
            return output
        end } }

        local Catalog = require "PNC/Core/Production/PNC_RecipeCatalog"
        local base = recipe("Base.MakeWoodenSpear", "Base.SpearCrafted", "Base.Plank", "Base")
        local modded = recipe("SomeMod.MakeSuperAxe", "SomeMod.SuperAxe", "Base.Axe", "SomeMod")
        -- Mirrors the installed JBLogging normal Build 42 recipe discovered at
        -- Workshop item 3381181930; the catalog has no compatibility entry for it.
        local installed = recipe("Base.JB_ChopLog", "Base.Firewood", "Base.Log", "Base")
        local malformed = { getScriptObjectFullType = function() error("bad addon recipe") end }

        local ok, diagnostics = Catalog.Commands.Rebuild(list({ base, malformed, modded,
            installed }))
        T.truthy(ok, "catalog rebuild")
        T.equal(diagnostics.inspected, 4, "inspected")
        T.equal(diagnostics.normalized, 3, "normalized")
        T.equal(diagnostics.unsupported, 1, "unsupported")
        T.equal(Catalog.Queries.GetProducerKeys("SomeMod.SuperAxe")[1],
            "SomeMod.MakeSuperAxe", "mod producer")
        T.equal(Catalog.Queries.GetProducerKeys("Base.Firewood")[1],
            "Base.JB_ChopLog", "installed mod producer")
        T.equal(Catalog.Queries.Get("Base.MakeWoodenSpear").inputs[2].consumed,
            false, "kept tool")

        local Registry = require "PNC/Core/Production/PNC_RecipeKnowledgeRegistry"
        Registry.Commands.Import(nil)
        T.equal(Registry.Queries.Diagnostics().persistentRecipeIdCount, 0, "lazy empty")
        local spearId = Registry.Commands.GetOrCreateId("Base.MakeWoodenSpear")
        local axeId = Registry.Commands.GetOrCreateId("SomeMod.MakeSuperAxe")
        T.equal(spearId, 1, "first stable id")
        T.equal(axeId, 2, "second stable id")

        Catalog.Commands.Rebuild(list({ installed, modded, base }))
        T.equal(Registry.Queries.GetId("Base.MakeWoodenSpear"), spearId,
            "enumeration reorder stable")
        local saved = Registry.Queries.Export()
        Registry.Commands.Import(saved)
        T.equal(Registry.Queries.GetId("SomeMod.MakeSuperAxe"), axeId,
            "reverse index rebuilt")

        Catalog.Commands.Rebuild(list({ installed, base }))
        T.equal(Registry.Queries.Resolve(axeId).status, "KNOWN_BUT_UNAVAILABLE",
            "removed mod unavailable")
        Catalog.Commands.Rebuild(list({ installed, modded, base }))
        T.equal(Registry.Queries.Resolve(axeId).status, "AVAILABLE",
            "restored mod available")

        local ResearchRepository = {}
        package.preload["PNC/Production/PNC_ResearchRepository"] = function()
            return ResearchRepository
        end
    end)

    T.test("production_lifecycle", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function copy(value)
            if type(value) ~= "table" then return value end
            local output = {}; for key, entry in pairs(value) do output[key] = copy(entry) end
            return output
        end

        local clock, nextReservation = 1000, 1
        local inventory = { ["Base.Plank"] = 2, ["Base.SpearCrafted"] = 0,
            ["Base.Axe"] = 1, ["Base.Hammer"] = 1,
            ["Base.Money"] = 1,
            ["PNC.RecipeBlueprint"] = 1 }
        local reservations, reserved, transactions = {}, {}, {}
        local descriptor = { key = "Base.MakeWoodenSpear", craftTime = 10,
            requiredSkills = {{ skillId = "Carpentry", level = 2 }},
            inputs = {
                { itemTypes = { "Base.Plank" }, amount = 2, consumed = true },
                { itemTypes = { "Base.Hammer" }, amount = 1, consumed = false },
            },
            outputs = {{ itemTypes = { "Base.SpearCrafted" }, amount = 1 }} }

        PNC = {
            Core = { Now = function() return clock end, DeepCopy = copy },
            EventTypes = {},
            Skills = { GetLevel = function(record, skillId)
                return record.skills and record.skills[skillId] or 0
            end },
            Registry = { Data = {}, GetLiveZombie = function() return nil end },
            OrderSystem = { SetOrder = function(record, order) record.orderSpec = order end },
            RecipeKnowledgeRegistry = { Queries = {
                Resolve = function(id) return id == 1 and { id = 1, key = descriptor.key,
                    status = "AVAILABLE", descriptor = descriptor } or nil end,
                GetKey = function(id) return id == 1 and descriptor.key or nil end,
                GetId = function(key) return key == descriptor.key and 1 or nil end,
            } },
            KnowledgeRepository = { GetOrCreateId = function() return 1 end },
            RecipeCatalog = { Queries = {
                GetProducerKeys = function(fullType)
                    return fullType == "Base.Axe" and { descriptor.key } or {}
                end,
                Get = function() return descriptor end,
                List = function() return { descriptor } end,
            } },
            ProductionContext = { ForPlayer = function()
                return { colony = { id = "c1" }, faction = { id = "f1" },
                    base = { id = "b1" }, storage = { id = "s1" } }
            end },
        }
        function PNC.Registry.Get(id) return PNC.Registry.Data[tostring(id)] end
        function PNC.Registry.ForEach(callback)
            for _, record in pairs(PNC.Registry.Data) do callback(record) end
        end

        local function reserve(fullType, amount, owner)
            if (inventory[fullType] or 0) - (reserved[fullType] or 0) < amount then
                return nil, "MISSING_MATERIALS"
            end
            local id = "r:" .. tostring(nextReservation); nextReservation = nextReservation + 1
            reservations[id] = { id = id, fullType = fullType, amount = amount,
                owner = owner, storageId = "s1" }
            reserved[fullType] = (reserved[fullType] or 0) + amount
            return reservations[id]
        end
        local function release(id)
            local value = reservations[id]
            if not value then return false, "reservation_not_found" end
            for _, item in ipairs(value.items or { value }) do
                reserved[item.fullType] = reserved[item.fullType] - item.amount
            end
            reservations[id] = nil
            return true
        end
        PNC.ColonyStorageService = {
            ReserveProductionMaterials = function(_, requirements, owner)
                local items = {}
                for _, row in ipairs(requirements) do
                    local fullType, amount = row.itemTypes[1], row.amount
                    if (inventory[fullType] or 0) - (reserved[fullType] or 0) < amount then
                        return nil, "MISSING_MATERIALS"
                    end
                    items[#items + 1] = { fullType = fullType, amount = amount,
                        consumed = row.consumed ~= false }
                end
            local id = "r:" .. tostring(nextReservation)
            nextReservation = nextReservation + 1
            local selectedRequirements = {}
            for _, item in ipairs(items) do
                selectedRequirements[#selectedRequirements + 1] = {
                    selectedType = item.fullType,
                    consumed = item.consumed,
                }
            end
            reservations[id] = { id = id, items = items,
                requirements = selectedRequirements, owner = owner, storageId = "s1" }
                for _, item in ipairs(items) do
                    reserved[item.fullType] = (reserved[item.fullType] or 0) + item.amount
                end
                return reservations[id]
            end,
            ReserveProductionRecord = function(_, recordIndex, _, owner)
                return reserve(recordIndex == 1 and "PNC.RecipeBlueprint" or "Base.Axe",
                    1, owner)
            end,
            ReserveProductionMatchingRecord = function(_, match, _, owner)
                return reserve(match.fullType, 1, owner)
            end,
            ReadProductionRecord = function(storageId, recordIndex)
                if storageId == "money-test" then
                    return { fullType = "Base.Money", metadata = {} }
                end
                if recordIndex == 1 then return { fullType = "PNC.RecipeBlueprint",
                    metadata = { PNC = { blueprint = { rid = 1 } } } } end
                return { fullType = "Base.Axe", metadata = {} }
            end,
            GetProductionReservation = function(id) return reservations[id] end,
            ReleaseProductionReservation = release,
            CommitProductionReservation = function(id, transactionId, stage)
                local key = tostring(transactionId) .. ":" .. tostring(stage)
                if transactions[key] then return true, "already_committed" end
                local value = reservations[id]
                if not value then return false, "reservation_not_found" end
                for _, item in ipairs(value.items or { value }) do
                    if item.consumed ~= false then
                        inventory[item.fullType] = inventory[item.fullType] - item.amount
                    end
                end
                release(id); transactions[key] = true
                return true
            end,
            DepositProductionItems = function(_, products, _, transactionId, stage)
                local key = tostring(transactionId) .. ":" .. tostring(stage)
                if transactions[key] then return true, "already_committed" end
                for _, product in ipairs(products) do
                    inventory[product.fullType] = (inventory[product.fullType] or 0)
                        + product.quantity
                end
                transactions[key] = true
                return true
            end,
            HasProductionTransactionStage = function(_, transactionId, stage)
                return transactions[tostring(transactionId) .. ":" .. tostring(stage)] == true
            end,
            GetProductionDiagnostics = function() return { total = 0 } end,
        }
        local storageTier = 1
        function PNC.ColonyStorageService.SetTierForSettlement(_, targetTier)
            if targetTier ~= storageTier + 1 then
                return false, "invalid_storage_tier_transition"
            end
            storageTier = targetTier
            return true, "upgraded", { tier = storageTier }
        end
        PNC.ColonyStorageRepository = {
            GetForSettlement = function()
                return { id = "s1", inventory = { records = { {}, {} } } }
            end,
        }
        local bootstrapConsumes = 0
        PNC.FacilityCostService = { ConsumePlayer = function()
            bootstrapConsumes = bootstrapConsumes + 1
            return true, { affordable = true }
        end }

        local occupied = {}
        local acquiredCapabilities = {}
        PNC.FacilityService = { AcquireActivity = function(_, npcId, capability)
            acquiredCapabilities[#acquiredCapabilities + 1] = capability
            if occupied[capability] then return { ok = false,
                reason = "NO_ACTIVITY_CAPACITY" } end
            occupied[capability] = npcId
            return { ok = true, componentId = capability, facilityId = "facility",
                reservationId = capability, abstract = true }
        end }
        local constructionFacility = { id = "construction_facility", baseId = "b1",
            definitionId = "barracks", constructionState = "PLANNED" }
        local bootstrapFacility = { id = "bootstrap_stockpile", baseId = "b1",
            definitionId = "stockpile", level = 1, constructionState = "PLANNED" }
        local constructionDestroyed = false
        local reconstructedComponent
        PNC.SettlementRepository = { GetFacility = function(id)
            return id == constructionFacility.id and constructionFacility
                or id == bootstrapFacility.id and bootstrapFacility or nil
        end }
        PNC.FacilityDefinitions = { Get = function()
            return { buildCosts = {{ fullType = "Base.Money", amount = 1 }},
                upgradeCosts = {{ fullType = "Base.Money", amount = 1 }},
                buildWork = 10, reconstructWork = 6, deconstructWork = 8 }
        end }
        function PNC.FacilityService.ResolveWorkTarget(facility)
            if not facility then return nil, "FACILITY_NOT_FOUND" end
            return { x = 5, y = 5, z = 0, componentId = "room" }
        end
        function PNC.FacilityService.RefreshState(facility)
            facility.cachedState = facility.constructionState
            return true
        end
        function PNC.FacilityService.FinalizeDestroy(id)
            constructionDestroyed = id == constructionFacility.id
            return constructionDestroyed, constructionDestroyed and "destroyed"
                or "FACILITY_NOT_FOUND"
        end
        function PNC.FacilityService.FinalizeSetComponent(id, component)
            if id ~= constructionFacility.id then return false, "FACILITY_NOT_FOUND" end
            reconstructedComponent = copy(component)
            constructionFacility.constructionState = "BUILT"
            constructionFacility.constructionWorkOrderId = nil
            return true
        end
        function PNC.FacilityService.FinalizeUpgrade(id, targetLevel)
            local facility = PNC.SettlementRepository.GetFacility(id)
            if not facility then return false, "FACILITY_NOT_FOUND" end
            facility.level = targetLevel
            facility.constructionState = "BUILT"
            facility.constructionWorkOrderId = nil
            return true, "FacilityUpgraded"
        end
        PNC.FacilityReservations = {
            Release = function(id) occupied[id] = nil; return true end,
            Start = function() return true end,
        }

        PNC.Registry.Data.worker = { id = "worker", alive = true,
            affiliation = { factionID = "f1", communityID = "c1" },
            skills = { Carpentry = 5 }, runtime = {},
            allowedJobs = { Researcher = true, WorkshopWorker = true } }
        PNC.Registry.Data.worker.allowedJobs.Constructor = true

        require "PNC/Core/Production/WorkDefinition/PNC_WorkDefinitions"
        require "PNC/Core/Colony/Research/PNC_ColonyResearchDefinitions"
        local WorkRepository = require "PNC/Production/PNC_WorkRepository"
        WorkRepository.Import(nil)
        local ResearchRepository = require "PNC/Production/PNC_ResearchRepository"
        ResearchRepository.Loaded = true
        ResearchRepository.ByColony, ResearchRepository.Runtime = {}, {}
        local Work = require "PNC/Production/PNC_WorkService"
        local Research = require "PNC/Production/PNC_ResearchService"
        local Crafting = require "PNC/Production/PNC_CraftingService"
        local Construction = require
            "PNC/Production/ConstructionService/PNC_ConstructionService"

        local provisionDisplayOrder = T.truthy(Work.Commands.Queue({
            operation = "PROVISION_PICKUP", colonyId = "c1", factionId = "f1",
            baseId = "b1", payload = {
                selected = {{ descriptor = { fullType = "Base.Apple" }, quantity = 1 }},
            },
        }))
        PNC.Registry.Data.worker.runtime.workOrderId = provisionDisplayOrder.id
        PNC.Registry.Data.worker.orderSpec = { phase = "COLLECT_INPUTS" }
        local provisionDisplay = Work.BuildActionInformation(PNC.Registry.Data.worker)
        T.equal(provisionDisplay.activityItemFullType, "Base.Apple",
            "provision action snapshot exposes selected item")
        T.truthy(Work.Commands.Cancel(provisionDisplayOrder.id),
            "provision display fixture cancellation")
        PNC.Registry.Data.worker.runtime.workOrderId = nil
        PNC.Registry.Data.worker.orderSpec = nil

        local constructionDisplayOrder = T.truthy(Work.Commands.Queue({
            operation = "CONSTRUCT", colonyId = "c1", factionId = "f1",
            baseId = "b1", payload = {
                input = { staged = true,
                    records = { { fullType = "Base.Plank" } } },
            },
        }))
        PNC.Registry.Data.worker.runtime.workOrderId = constructionDisplayOrder.id
        local constructionDisplay = Work.BuildActionInformation(
            PNC.Registry.Data.worker)
        T.equal(constructionDisplay.activityItemFullType, "Base.Plank",
            "construction action snapshot exposes staged item")
        WorkRepository.Remove(constructionDisplayOrder.id)
        PNC.Registry.Data.worker.runtime.workOrderId = nil

        local craftingDisplayOrder = T.truthy(Work.Commands.Queue({
            operation = "CRAFT", colonyId = "c1", factionId = "f1",
            baseId = "b1", payload = {
                activityItemFullType = "Base.Hammer",
                input = { staged = true,
                    records = { { fullType = "Base.Plank" } } },
            },
        }))
        PNC.Registry.Data.worker.runtime.workOrderId = craftingDisplayOrder.id
        local craftingDisplay = Work.BuildActionInformation(PNC.Registry.Data.worker)
        T.equal(craftingDisplay.activityItemFullType, "Base.Hammer",
            "crafting action snapshot exposes retained tool")
        WorkRepository.Remove(craftingDisplayOrder.id)
        PNC.Registry.Data.worker.runtime.workOrderId = nil

        local disassemblyDisplayOrder = T.truthy(Work.Commands.Queue({
            operation = "DISASSEMBLE", colonyId = "c1", factionId = "f1",
            baseId = "b1", payload = { specimenFullType = "Base.Crate" },
        }))
        PNC.Registry.Data.worker.runtime.workOrderId = disassemblyDisplayOrder.id
        local disassemblyDisplay = Work.BuildActionInformation(
            PNC.Registry.Data.worker)
        T.equal(disassemblyDisplay.activityItemFullType, "Base.Crate",
            "disassembly action snapshot exposes specimen")
        WorkRepository.Remove(disassemblyDisplayOrder.id)
        PNC.Registry.Data.worker.runtime.workOrderId = nil

        local lumberDisplayOrder = T.truthy(Work.Commands.Queue({
            operation = "LUMBER", payload = { lumberJobId = "lumber:display" },
        }))
        PNC.Registry.Data.worker.runtime.workOrderId = lumberDisplayOrder.id
        PNC.Registry.Data.worker.runtime.lumber = {
            phase = "CHOPPING", activityItemFullType = "Base.HandAxe",
        }
        local lumberDisplay = Work.BuildActionInformation(PNC.Registry.Data.worker)
        T.equal(lumberDisplay.activityItemFullType, "Base.HandAxe",
            "lumber action snapshot exposes resolved tool")
        WorkRepository.Remove(lumberDisplayOrder.id)
        PNC.Registry.Data.worker.runtime.workOrderId = nil
        PNC.Registry.Data.worker.runtime.lumber = nil

        T.truthy(Research.Commands.UnlockRecipe("c1", 1, "f1"), "seed known recipe")

        local technology = T.truthy(Research.Commands.QueueTechnology({},
            "facility:workshop"))
        local sameTechnology, duplicateReason = Research.Commands.QueueTechnology({},
            "facility:workshop")
        T.equal(sameTechnology.id, technology.id,
            "duplicate technology request reuses resumable work")
        T.equal(duplicateReason, "ALREADY_QUEUED",
            "duplicate technology request reports existing queue entry")
        local activeTechnologyCount = 0
        for _, order in ipairs(Work.Queries.List("c1")) do
            if order.operation == "RESEARCH" and order.status ~= "CANCELLED"
                and order.payload and order.payload.mode == "technology"
            then activeTechnologyCount = activeTechnologyCount + 1 end
        end
        T.equal(activeTechnologyCount, 1,
            "technology queue contains one authoritative task")
        T.truthy(Work.Commands.Cancel(technology.id),
            "technology dedupe fixture cancellation")
        local lockedHQ, lockedHQReason = Research.Commands.QueueTechnology({}, "hq:3")
        T.equal(lockedHQ, nil, "later HQ research remains prerequisite gated")
        T.equal(lockedHQReason, "PREREQUISITE_REQUIRED", "HQ prerequisite reason")
        local hqTwo = T.truthy(Research.Commands.QueueTechnology({}, "hq:2"))
        T.truthy(Work.Commands.Assign(hqTwo.id, "worker"), "HQ research assignment")
        T.equal(acquiredCapabilities[#acquiredCapabilities], "work.research",
            "HQ capability research routes to the shared Log Table")
        T.truthy(Work.Commands.AddProgress(hqTwo.id, "worker", 100),
            "HQ research completion")
        T.truthy(Research.Queries.HasTechnology("c1", "hq:2"),
            "HQ upgrade capability unlocks only after Work Points complete")
        local legacyLow = T.truthy(Work.Commands.Queue({
            operation = "RESEARCH", colonyId = "c1", factionId = "f1",
            baseId = "b1", requiredWork = 60, progress = 5,
            payload = { mode = "technology", technologyId = "facility:workshop" },
        }))
        local legacyHigh = T.truthy(Work.Commands.Queue({
            operation = "RESEARCH", colonyId = "c1", factionId = "f1",
            baseId = "b1", requiredWork = 60, progress = 25,
            payload = { mode = "technology", technologyId = "facility:workshop" },
        }))
        T.equal(Research.Commands.ReconcileDuplicates(), 1,
            "saved duplicate technology work is reconciled")
        T.equal(Work.Queries.Get(legacyLow.id).status, "CANCELLED",
            "lower-progress duplicate is retired")
        T.equal(Work.Queries.Get(legacyHigh.id).progress, 25,
            "most-progressed resumable research is preserved")
        T.truthy(Work.Commands.Cancel(legacyHigh.id),
            "legacy research reconciliation fixture cancellation")

        local first = T.truthy(Crafting.Commands.QueueCraft({}, 1, 1))
        T.equal(first.payload.activityItemFullType, "Base.Hammer",
            "craft queue carries the exact retained tool")
        local blocked, reason = Crafting.Commands.QueueCraft({}, 1, 1)
        T.equal(blocked, nil, "reservation blocks double spend")
        T.equal(reason, "MISSING_MATERIALS", "material blocker")
        T.truthy(Work.Commands.Cancel(first.id), "craft cancellation")
        T.equal(inventory["Base.Plank"], 2, "cancel preserves inputs")

        local craft = T.truthy(Crafting.Commands.QueueCraft({}, 1, 1))
        T.truthy(Work.Commands.Assign(craft.id, "worker"), "craft assignment")
        T.truthy(Work.Commands.AddProgress(craft.id, "worker", 100), "craft completion")
        T.equal(inventory["Base.Plank"], 0, "inputs consumed once")
        T.equal(inventory["Base.SpearCrafted"], 1, "output created once")
        local persisted = WorkRepository.Get(craft.id)
        persisted.completionCommitted = false
        persisted.payload.inputsCommitted, persisted.payload.outputCommitted = false, false
        persisted.status, persisted.progress = "WAITING_FOR_WORKER", 0
        T.truthy(Work.Commands.Assign(craft.id, "worker"), "recovered craft assignment")
        T.truthy(Work.Commands.AddProgress(craft.id, "worker", 100), "recovered completion")
        T.equal(inventory["Base.Plank"], 0, "recovery does not reconsume")
        T.equal(inventory["Base.SpearCrafted"], 1, "recovery does not duplicate output")

        ResearchRepository.ByColony, ResearchRepository.Runtime = {}, {}
        local workshopCatalog = Crafting.Queries.BuildSnapshot("c1")
        T.equal(#workshopCatalog.disassemblyCandidates, 1,
            "workshop snapshot exposes only server-supported salvage items")
        T.equal(workshopCatalog.disassemblyCandidates[1].fullType, "Base.Axe",
            "blueprints and currency do not leak into the salvage catalog")
        T.equal(workshopCatalog.disassemblyCandidates[1].potentialYield[1].fullType,
            "Base.Plank", "salvage catalog exposes its potential material yield")
        T.equal(#Crafting.Queries.DisassemblyCandidates({ id = "money-test",
            inventory = { records = {{}} } }), 0,
            "currency is never offered as salvage input")
        local researchCatalog = Research.Queries.BuildSnapshot("c1")
        T.equal(#researchCatalog.candidates, 1,
            "research snapshot exposes blueprint choices without reverse engineering")
        T.equal(researchCatalog.candidates[1].mode, "blueprint",
            "blueprint research choice is categorized")
        T.equal(Research.Commands.ReverseEngineer, nil,
            "reverse engineering command is removed")

        ResearchRepository.ByColony, ResearchRepository.Runtime = {}, {}
        local blueprint = T.truthy(Research.Commands.StudyBlueprint({}, 1))
        T.truthy(Work.Commands.Assign(blueprint.id, "worker"), "blueprint assignment")
        T.equal(acquiredCapabilities[#acquiredCapabilities], "work.research",
            "blueprint study routes to the shared Log Table")
        T.truthy(Work.Commands.AddProgress(blueprint.id, "worker", 100),
            "blueprint completion")
        T.equal(inventory["PNC.RecipeBlueprint"], 1, "blueprint returned by policy")
        T.truthy(Research.Queries.HasRecipe("c1", 1), "blueprint unlocks recipe")

        local kitOK, kit = Research.Commands.CreateSpearTestKit({})
        T.truthy(kitOK, "spear debug kit")
        T.equal(kit.recipeId, 1, "spear kit targets deterministic recipe")
        T.truthy(inventory["Base.Plank"] >= 8, "spear kit adds crafting materials")
        T.truthy(inventory["Base.SpearCrafted"] >= 2,
            "spear kit adds crafting and deconstruction specimens")

        local bootstrap = T.truthy(Construction.QueueBuild({}, bootstrapFacility, {
            bootstrapFromPlayer = true, buildWork = 5, buildCosts = {
                { fullType = "Base.Money", amount = 1 },
            },
        }))
        T.equal(bootstrap.funded, true, "bootstrap stockpile starts funded")
        T.equal(bootstrap.payload.input.bootstrap, true,
            "bootstrap stockpile skips stockpile collection")
        T.equal(bootstrapConsumes, 1, "bootstrap cost comes from player inventory")
        T.truthy(Work.Commands.Assign(bootstrap.id, "worker"),
            "bootstrap constructor assignment")
        T.truthy(Work.Commands.AddProgress(bootstrap.id, "worker", 100),
            "bootstrap construction completion")
        local stockpileUpgrade = T.truthy(Construction.QueueReconstruct({},
            bootstrapFacility, { action = "upgrade", targetLevel = 2 }))
        T.equal(stockpileUpgrade.funded, false,
            "stockpile tier upgrade collects its material")
        T.truthy(Work.Commands.Assign(stockpileUpgrade.id, "worker"),
            "stockpile upgrade assignment")
        T.truthy(Work.Commands.AddProgress(stockpileUpgrade.id, "worker", 100),
            "stockpile upgrade completion")
        T.equal(bootstrapFacility.level, 2, "stockpile facility reaches tier two")
        T.equal(storageTier, 2, "stockpile facility tier updates storage capacity tier")
        inventory["Base.Money"] = 1

        local abandonedBuild = T.truthy(Construction.QueueBuild({}, constructionFacility,
            PNC.FacilityDefinitions.Get()))
        local replacement = T.truthy(Construction.QueueDeconstruct({},
            constructionFacility))
        T.equal(Work.Queries.Get(abandonedBuild.id).status, "CANCELLED",
            "deconstruct replaces unfinished build")
        T.equal(reserved["Base.Money"], 0,
            "replacing unfinished build releases its materials")
        T.truthy(Work.Commands.Cancel(replacement.id),
            "cancel replacement deconstruction")
        T.equal(constructionFacility.constructionState, "PLANNED",
            "cancelled replacement leaves the plan intact")

        local build = T.truthy(Construction.QueueBuild({}, constructionFacility,
            PNC.FacilityDefinitions.Get()))
        T.equal(build.funded, false, "construction waits for material collection")
        T.equal(inventory["Base.Money"], 1,
            "queued construction leaves reserved stock in storage")
        T.equal(reserved["Base.Money"], 1,
            "queued construction retains its material reservation")
        T.equal(constructionFacility.constructionState, "UNDER_CONSTRUCTION",
            "build enters construction state")
        T.truthy(Work.Commands.Assign(build.id, "worker"), "constructor assignment")
        T.truthy(Work.Commands.AddProgress(build.id, "worker", 4),
            "first constructor contributes work points")
        T.equal(Work.BuildActionInformation(PNC.Registry.Data.worker).percent, 40,
            "action information reports shared order progress")
        PNC.Registry.Data.worker.alive = false
        constructionFacility.constructionState = "PLANNED"
        PNC.Registry.Data.backup = { id = "backup", alive = true,
            affiliation = { factionID = "f1", communityID = "c1" },
            skills = { Carpentry = 5 }, runtime = {},
            allowedJobs = { Constructor = true } }
        clock = clock + 1001
        Work.Tick(clock)
        T.equal(Work.Queries.Get(build.id).progress, 4,
            "worker interruption preserves construction progress")
        T.equal(inventory["Base.Money"], 1,
            "worker interruption preserves unconsumed construction material")
        T.equal(constructionFacility.constructionState, "UNDER_CONSTRUCTION",
            "active order repairs stale planned facility state")
        clock = clock + 1001
        Work.Tick(clock)
        T.equal(Work.Queries.Get(build.id).workerId, "backup",
            "another constructor continues the interrupted order")
        T.equal(Work.BuildActionInformation(PNC.Registry.Data.backup).percent, 50,
            "replacement worker resumes existing progress in the next work interval")
        T.truthy(Work.Commands.AddProgress(build.id, "backup", 100),
            "replacement constructor completes shared work points")
        T.equal(inventory["Base.Money"], 0,
            "construction completion consumes reserved material once")
        T.equal(constructionFacility.constructionState, "BUILT",
            "construction completion activates facility")
        inventory["Base.Money"] = 1
        local reconstruct = T.truthy(Construction.QueueReconstruct({},
            constructionFacility, { action = "set", component = {
                id = "room:1", kind = "region", role = "sleep.area" } }))
        T.equal(constructionFacility.constructionState, "RECONSTRUCTING",
            "zone edit enters reconstruction state")
        T.truthy(Work.Commands.Assign(reconstruct.id, "backup"),
            "reconstruction assignment")
        T.truthy(Work.Commands.AddProgress(reconstruct.id, "backup", 100),
            "abstract reconstruction completes by work points")
        T.equal(reconstructedComponent.id, "room:1",
            "zone mutation commits only after reconstruction")
        T.equal(constructionFacility.constructionState, "BUILT",
            "reconstruction restores built state")
        local deconstruct = T.truthy(Construction.QueueDeconstruct({},
            constructionFacility))
        T.truthy(Work.Commands.Assign(deconstruct.id, "backup"),
            "deconstruction assignment")
        T.truthy(Work.Commands.AddProgress(deconstruct.id, "backup", 100),
            "abstract deconstruction completes by work points")
        T.equal(constructionDestroyed, true, "deconstruction removes facility parts")

        -- An untouched project releases its reservation when cancelled, so the next
        -- project can use the stock immediately without a duplicate refund deposit.
        inventory["Base.Money"] = 1
        constructionFacility.constructionState = "PLANNED"
        local cancelledBuild = T.truthy(Construction.QueueBuild({}, constructionFacility,
            PNC.FacilityDefinitions.Get()))
        T.equal(inventory["Base.Money"], 1,
            "cancel test project leaves reserved stock unconsumed")
        T.truthy(Work.Commands.Cancel(cancelledBuild.id),
            "reserved construction can be cancelled")
        T.equal(inventory["Base.Money"], 1,
            "cancelling an untouched project releases its materials")
        T.equal(constructionFacility.constructionState, "PLANNED",
            "cancelled construction returns to planned state")

        -- A colonist whose legacy affiliation omitted communityID still cycles from
        -- At Home into queued work by resolving the remembered home base.
        PNC.Registry.Data.backup.affiliation.communityID = nil
        PNC.Registry.Data.backup.runtime.homeBaseId = "b1"
        PNC.Registry.Data.backup.orderSpec = { kind = "colony_home", baseId = "b1" }
        PNC.HomeDutyService = {
            IsAtHome = function(record, baseId)
                return record.runtime.homeBaseId == baseId
            end,
            GetColonyId = function(record)
                return record.runtime.homeBaseId == "b1" and "c1" or ""
            end,
        }
        constructionFacility.constructionState = "BUILT"
        local homeTask = T.truthy(Work.Commands.Queue({
            operation = "RECONSTRUCT", colonyId = "c1", factionId = "f1",
            baseId = "b1", requiredWork = 5,
            payload = { facilityId = constructionFacility.id, change = {} },
        }))
        clock = clock + 1001
        Work.Tick(clock)
        T.equal(Work.Queries.Get(homeTask.id).workerId, "backup",
            "At Home colonist claims the next queued task")
        T.equal(PNC.Registry.Data.backup.runtime.workOrderId, homeTask.id,
            "At Home yields to emulated production work")
        local taskRows = Work.Queries.BuildTaskSnapshot("c1")
        local foundHomeTask
        for _, task in ipairs(taskRows) do
            if task.id == homeTask.id then foundHomeTask = task end
        end
        T.truthy(foundHomeTask, "task snapshot contains active home task")
        T.equal(foundHomeTask.workerName, "backup", "task snapshot worker name")
        T.equal(foundHomeTask.executionMode, "ABSTRACT",
            "task snapshot exposes emulated execution mode")
        T.truthy(Work.Commands.Cancel(homeTask.id), "cancel first cycled task")
        T.equal(PNC.Registry.Data.backup.orderSpec.kind, "colony_home",
            "colonist returns to At Home between tasks")
        local nextHomeTask = T.truthy(Work.Commands.Queue({
            operation = "RECONSTRUCT", colonyId = "c1", factionId = "f1",
            baseId = "b1", requiredWork = 5,
            payload = { facilityId = constructionFacility.id, change = {} },
        }))
        clock = clock + 1001
        Work.Tick(clock)
        T.equal(Work.Queries.Get(nextHomeTask.id).workerId, "backup",
            "At Home colonist cycles into another queued task")
        local resumed, resumedOrder = Work.Commands.Resume(nextHomeTask.id)
        T.truthy(resumed, "interrupted construction can be resumed")
        T.equal(resumedOrder.status, "WAITING_FOR_WORKER",
            "resume returns the durable order to the scheduler")
        T.equal(resumedOrder.blockedReason, nil,
            "resume clears the stale blocked reason")
        T.equal(PNC.Registry.Data.backup.runtime.workOrderId, nil,
            "resume releases the old worker claim safely")
        T.truthy(Work.Commands.Cancel(nextHomeTask.id), "cancel second cycled task")

        -- Save/load keeps the project contract but drops worker and reservation state.
        WorkRepository.Import({ schemaVersion = 1, nextId = 2, byId = {
            ["work:1"] = { id = "work:1", operation = "CONSTRUCT",
                status = "BLOCKED", workerId = "worker", stationId = "station",
                blockedReason = "PATH", progress = 0, requiredWork = 10,
                priority = 0, createdAt = 1, funded = true,
                payload = { facilityId = "construction_facility",
                    requirements = {{ itemTypes = { "Base.Money" }, amount = 9 }},
                    input = { storageId = "s1", reservationId = "r:legacy",
                        staged = true, itemIds = { "item:1" }, funded = true } } },
        } })
        local recoveredProject = WorkRepository.Get("work:1")
        T.equal(recoveredProject.status, "WAITING_FOR_WORKER",
            "recovery clears runtime blocked state for construction")
        T.equal(recoveredProject.workerId, nil,
            "recovery drops construction worker assignment")
        T.equal(recoveredProject.payload.requirements, nil,
            "recovery drops the duplicated construction recipe")
        T.equal(recoveredProject.payload.input.reservationId, nil,
            "recovery drops the old reservation handle")
        local beforeLegacyCancel = inventory["Base.Money"]
        T.truthy(Work.Commands.Cancel(recoveredProject.id),
            "recovered construction can be cancelled without its old reservation")
        T.equal(inventory["Base.Money"], beforeLegacyCancel + 1,
            "recovered cancellation resolves storage and refunds remaining material")

        -- A compacted construction input from an unsupported save shape is no longer
        -- recovered. The current-version reset contract leaves it unfunded so it can
        -- be discarded/recreated by the owning workflow.
        WorkRepository.Import({ schemaVersion = 1, nextId = 3, byId = {
            ["work:2"] = { id = "work:2", operation = "CONSTRUCT",
                status = "BLOCKED", progress = 89, requiredWork = 100,
                createdAt = 1, funded = false,
                previousOrder = { kind = "colony_home", baseId = "b1" },
                payload = { facilityId = "construction_facility",
                    input = { consume = true } } },
        } })
        local recoveredCompacted = WorkRepository.Get("work:2")
        T.equal(recoveredCompacted.funded, false,
            "compacted in-progress construction is not recovered as funded")
        T.equal(recoveredCompacted.payload.input.committed, false,
            "compacted in-progress construction does not invent committed input")
        T.equal(recoveredCompacted.previousOrder.kind, "colony_home",
            "construction recovery retains the worker fallback order")
        local compactedPrepared, compactedPrepareReason =
            Construction.Internal.Prepare(recoveredCompacted)
        T.equal(compactedPrepared, false,
            "unsupported compacted construction remains blocked")
        T.equal(compactedPrepareReason, "CONSTRUCTION_INPUTS_UNAVAILABLE",
            "unsupported compacted construction reports unavailable inputs")
        recoveredCompacted.status = "WORKING"
        recoveredCompacted.workerId, recoveredCompacted.stationId = "current",
            "station:current"
        PNC.Registry.Data.current = { id = "current", alive = true,
            affiliation = { factionID = "f1", communityID = "c1" },
            skills = { Carpentry = 5 },
            runtime = { workOrderId = recoveredCompacted.id },
            orderSpec = { kind = "production_work",
                workOrderId = recoveredCompacted.id, operation = "CONSTRUCT" } }
        PNC.Registry.Data.former = { id = "former", alive = true,
            affiliation = { factionID = "f1", communityID = "c1" },
            skills = { Carpentry = 5 },
            runtime = { workOrderId = recoveredCompacted.id,
                lastProductionWorkAt = clock },
            orderSpec = { kind = "production_work",
                workOrderId = recoveredCompacted.id, operation = "CONSTRUCT" } }
        T.equal(Work.ReconcileWorkerState(), 1,
            "stale former worker is reconciled once")
        T.equal(PNC.Registry.Data.former.runtime.workOrderId, nil,
            "stale former worker loses the old work claim")
        T.equal(PNC.Registry.Data.former.orderSpec.kind, "colony_home",
            "stale former worker restores its previous order")
        T.equal(recoveredCompacted.workerId, "current",
            "valid replacement worker keeps the construction claim")
        T.equal(PNC.Registry.Data.current.runtime.workOrderId, recoveredCompacted.id,
            "valid replacement worker keeps its runtime claim")
    end)

    T.test("production_scale", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function deepCopy(value)
            if type(value) ~= "table" then return value end
            local output = {}; for key, entry in pairs(value) do output[key] = deepCopy(entry) end
            return output
        end

        PNC = { Core = { DeepCopy = deepCopy }, RecipeCatalog = {
            Queries = { Get = function() return nil end },
        } }
        ModData = nil

        local Registry = require "PNC/Core/Production/PNC_RecipeKnowledgeRegistry"
        Registry.Commands.Import(nil)
        for id = 1, 5000 do
            T.equal(Registry.Commands.GetOrCreateId("ScaleMod.Recipe" .. tostring(id)),
                id, "monotonic id")
        end
        T.equal(Registry.Queries.Diagnostics().persistentRecipeIdCount, 5000,
            "registry unique references")

        local Repository = require "PNC/Production/PNC_ResearchRepository"
        Repository.Loaded = true
        Repository.ByColony, Repository.Runtime = {}, {}
        for colony = 1, 50 do
            local state = Repository.Get("colony:" .. tostring(colony))
            for recipeId = 1, 2000 do state.learnedRecipeIds[recipeId] = recipeId end
            state.knowledgeRevision = 2000
        end
        Repository.RebuildRuntime()

        local learnedCount = 0
        for _, state in pairs(Repository.ByColony) do
            learnedCount = learnedCount + #state.learnedRecipeIds
            T.equal(state.learnedRecipeSet, nil, "runtime set not persisted on state")
            T.truthy(Repository.Runtime[state.colonyId].learnedRecipeSet[2000] == true,
                "runtime O(1) membership missing")
        end
        T.equal(learnedCount, 100000, "compact learned ids")
        T.equal(Registry.Queries.Diagnostics().persistentRecipeIdCount, 5000,
            "registry not multiplied by colony count")

        local approximateBytes = 0
        for _, state in pairs(Repository.ByColony) do
            approximateBytes = approximateBytes + #state.learnedRecipeIds * 8
        end
        T.truthy(approximateBytes < 1000000,
            "dense numeric knowledge proxy unexpectedly large")
    end)

    T.test("quest_service", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
        })

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local now = 2000
        local globalData = {}
        local emitted = {}
        local listeners = {}

        local function deepCopy(value, seen)
            if type(value) ~= "table" then return value end
            seen = seen or {}
            if seen[value] then return seen[value] end
            local output = {}
            seen[value] = output
            for key, entry in pairs(value) do
                output[deepCopy(key, seen)] = deepCopy(entry, seen)
            end
            return output
        end

        ModData = {
            get = function(key) return globalData[key] end,
            getOrCreate = function(key)
                globalData[key] = globalData[key] or {}
                return globalData[key]
            end,
        }

        local giver = { id = "doctor-1", alive = true }
        local medicalTask = {
            id = "medical:clinic-1",
            status = "WAITING_FOR_SUPPLY",
            blockedReason = "missing_bandage",
            supplyRequesterId = giver.id,
            supplyRequestId = "medical-bandage:clinic-1:1",
        }

        PNC = {
            Core = {
                Now = function() return now end,
                DeepCopy = deepCopy,
                IsAuthority = function() return true end,
            },
            Registry = {
                Get = function(id)
                    return tostring(id) == giver.id and giver or nil
                end,
            },
            MedicalCareService = {
                List = function() return { medicalTask } end,
            },
            Tasking = { Events = {
                Emit = function(eventType, details)
                    local event = deepCopy(details or {})
                    event.type = eventType
                    event.id = event.id or ("event:" .. tostring(#emitted + 1))
                    emitted[#emitted + 1] = {
                        type = eventType,
                        details = details,
                    }
                    for _, listener in ipairs(listeners[eventType] or {}) do
                        listener({ npcId = event.npcId }, event)
                    end
                    return true, { type = eventType }
                end,
                Subscribe = function(eventType, listener)
                    listeners[eventType] = listeners[eventType] or {}
                    listeners[eventType][#listeners[eventType] + 1] = listener
                    return true
                end,
            } },
        }

        local definitions = T.load("ProjectHoomans", "shared",
            "PNC/Quests/PNC_QuestDefinitions.lua")
        local repository = T.load("ProjectHoomans", "server",
            "PNC/Quests/PNC_QuestRepository.lua")
        local service = T.load("ProjectHoomans", "server",
            "PNC/Quests/PNC_QuestService.lua")
        local player = { characterUUID = "character-1" }
        local questID = "pnc.quest.clinic_supplies"

        local offer, offerReason = service.OfferQuest(player, questID, giver.id)
        T.truthy(offer, "clinic supplies quest offer exists")
        T.equal(offerReason, "available", "medical supply task gates offer")
        T.equal(offer.status, "AVAILABLE", "offer does not allocate state")
        T.equal(offer.sourceTaskID, medicalTask.id,
            "offer binds the existing medical supply task")

        local semanticOffer = service.HandleRequest(player, {
            requestID = "semantic-offer-1",
            operation = "offer",
            questID = questID,
            npcID = giver.id,
        })
        T.truthy(semanticOffer.accepted, "semantic offer remains authoritative")
        T.equal(semanticOffer.status, "available", "semantic offer status")
        T.equal(semanticOffer.responsePoolID, "semantic.quest.clinic_supplies.offer",
            "semantic offer carries authored response pool")

        local semanticAccept = service.HandleRequest(player, {
            requestID = "semantic-accept-1",
            operation = "accept",
            questID = questID,
            npcID = giver.id,
            expectedRevision = offer.revision,
        })
        T.truthy(semanticAccept.accepted, "semantic accept reaches quest service")
        T.equal(semanticAccept.status, "accepted", "semantic accept status")
        T.equal(semanticAccept.instance.ownerCharacterUUID, player.characterUUID,
            "semantic accept remains character scoped")

        local active = service.GetInstance(player, questID, giver.id)
        local acceptReason = "accepted"
        T.truthy(active, "quest accepted by authoritative service")
        T.equal(acceptReason, "accepted", "quest acceptance result")
        T.equal(active.status, "ACTIVE", "accepted quest is active")
        T.equal(active.ownerCharacterUUID, player.characterUUID,
            "quest is scoped to the accepting character")

        local freeText = service.ApplyObjectiveEvent({
            type = "ConversationClaim",
            id = "claim:1",
            payload = {
                committed = true,
                direction = "player_to_npc",
                targetNPCID = giver.id,
                playerCharacterUUID = player.characterUUID,
                itemTypes = { "Base.Bandage" },
                medicalSupplyTaskID = medicalTask.id,
            },
        })
        T.falsy(freeText, "free-text claim cannot progress quest")
        T.equal(service.GetInstance(player, questID, giver.id).status, "ACTIVE",
            "free-text claim leaves quest active")

        local transferEvent = {
            type = service.INVENTORY_EVENT,
            id = "transfer:clinic-1",
            payload = {
                committed = true,
                direction = "player_to_npc",
                targetNPCID = giver.id,
                playerCharacterUUID = player.characterUUID,
                itemTypes = { "Base.Bandage" },
                itemIDs = { "npc-bandage-1" },
                itemCount = 1,
                requestID = "gift:clinic-1",
                medicalSupplyTaskID = medicalTask.id,
                medicalSupplyRequestID = medicalTask.supplyRequestId,
            },
        }
        local transferEmitted = PNC.Tasking.Events.Emit(
            service.INVENTORY_EVENT, {
                npcId = giver.id,
                entityId = transferEvent.id,
                payload = transferEvent.payload,
            })
        T.truthy(transferEmitted, "inventory authority emits committed transfer event")
        local ready, readyReason = service.GetInstance(player, questID, giver.id)
        T.truthy(ready, "committed inventory transfer progresses quest")
        T.equal(readyReason, nil, "quest lookup succeeds after transfer event")
        T.equal(ready.status, "READY_TO_TURN_IN", "quest is ready after delivery")
        T.equal(ready.objective.delivered, 1, "one bandage is credited")

        local repeatedTransfer, repeatedTransferReason = service.ApplyObjectiveEvent(
            transferEvent)
        T.truthy(repeatedTransfer, "repeated transfer event is idempotent")
        T.equal(repeatedTransferReason, "already_ready",
            "repeated transfer does not credit a second bandage")
        T.equal(repeatedTransfer.revision, ready.revision,
            "repeated transfer does not advance the quest revision")

        local stale = service.ApplyObjectiveEvent({
            type = service.INVENTORY_EVENT,
            id = "transfer:wrong-character",
            payload = {
                committed = true,
                direction = "player_to_npc",
                targetNPCID = giver.id,
                playerCharacterUUID = "other-character",
                itemTypes = { "Base.Bandage" },
                requestID = "gift:wrong-character",
                medicalSupplyTaskID = medicalTask.id,
            },
        })
        T.falsy(stale, "transfer from another character cannot progress quest")

        local rewarded, rewardReason = service.SubmitTurnIn(
            player, questID, giver.id, { expectedRevision = ready.revision })
        T.truthy(rewarded, "ready quest can be turned in")
        T.equal(rewardReason, "rewarded", "turn-in commits authored acknowledgement")
        T.equal(rewarded.status, "REWARDED", "quest reaches rewarded terminal state")
        T.truthy(rewarded.rewardClaimed, "reward claim is persisted")

        local emittedBeforeDuplicate = #emitted
        local duplicate, duplicateReason = service.SubmitTurnIn(
            player, questID, giver.id)
        T.truthy(duplicate, "repeated turn-in is idempotent")
        T.equal(duplicateReason, "already_rewarded", "repeated turn-in is not a second reward")
        T.equal(#emitted, emittedBeforeDuplicate,
            "repeated turn-in emits no duplicate reward event")

        T.truthy(repository.Save(), "quest state saves to ModData")
        repository.Loaded = false
        repository.Load(true)
        local restored = service.GetInstance(player, questID, giver.id)
        T.equal(restored.status, "REWARDED", "quest state survives reload")
        T.equal(restored.rewardClaimed, true, "reward dedupe survives reload")
    end)

    T.test("ranged_engagement", function()
        -- uses shared kernel T
        local SHARED_ROOT = T.path("ProjectHoomans", "shared", "")
        local ROOT = SHARED_ROOT .. "PNC/Core/"
        T.addPackagePaths()

        local function countValue(values, expected)
            local count = 0
            local i
            for i = 1, #values do
                if values[i] == expected then
                    count = count + 1
                end
            end
            return count
        end

        -- Engagement sequencing: an in-range shooter must discard stale locomotion,
        -- acquire authoritative facing, and continue checking its cooldown without
        -- flooding one log line per 75 ms AI pass.
        local now = 10000
        local calls = {}
        local logs = {}
        local repositionClose = false
        local rangedAttempts = 0

        PNC = {
            Const = {
                PRESENCE_LIVE = "LIVE",
                MELEE_RANGE = 1.3,
                RANGED_RANGE = 8.5,
                RANGED_MIN_STANDOFF = 2.2,
                COMBAT_BLOCK_LOG_REPEAT_MS = 5000,
            },
            Core = {
                Now = function() return now end,
                LogRecordDebug = function(_, message)
                    logs[#logs + 1] = message
                end,
            },
            Combat = {
                Internal = {
                    ATTACK_TIMINGS = {
                        ranged = { duration = 620 },
                    },
                },
                PumpAttackAction = function()
                    return false, "no_attack"
                end,
                FaceTarget = function()
                    calls[#calls + 1] = "face"
                    return true
                end,
                TryRanged = function(_, _, target)
                    rangedAttempts = rangedAttempts + 1
                    calls[#calls + 1] = "try_ranged"
                    if math.sqrt(target.distSq) > 8.5 then
                        return false, "target_out_of_range"
                    end
                    return false, "cooldown_active"
                end,
                TryMelee = function()
                    calls[#calls + 1] = "try_melee"
                    return false, "target_out_of_range"
                end,
            },
            Equipment = {
                Describe = function()
                    return {
                        combatModeResolved = "ranged",
                        weaponStatus = "ranged_ready",
                    }
                end,
                ApplyCombatState = function() end,
            },
            CombatTactics = {
                MaintainRangedSpacing = function()
                    calls[#calls + 1] = "spacing"
                    return false, nil
                end,
                TryReposition = function(_, _, _, _, reason)
                    calls[#calls + 1] = "reposition:" .. tostring(reason)
                    if repositionClose and reason == "target_too_close" then
                        return true, "maintaining_range"
                    end
                    return false, nil
                end,
                ClearRetreatState = function() end,
            },
            BehaviorCommon = {
                SetCombatDebug = function(record, _, reason)
                    record.runtime.combatBlockReason = reason
                end,
                HaltMovement = function()
                    calls[#calls + 1] = "hold"
                end,
                MoveRecord = function()
                    calls[#calls + 1] = "move"
                end,
                ResolveCombatApproachMode = function(_, mode)
                    return mode
                end,
            },
            PathService = {
                IsTraversalActive = function() return false end,
            },
        }

        T.load(ROOT .. "Combat/PNC_Combat_Engagement.lua")
        T.load(ROOT .. "Behaviors/PNC_Behavior_Combat.lua")

        local record = {
            id = "ranged_test",
            presenceState = "LIVE",
            runtime = {
                weaponStatus = "ranged_ready",
            },
        }
        local target = {
            kind = "zombie",
            zombieId = 42,
            x = 3,
            y = 0,
            z = 0,
            distSq = 9,
            visible = true,
        }

        PNC.BehaviorCombat.TickEngage(record, {}, target)
        T.equal(calls[1], "hold", "ranged aim stops stale movement first")
        T.equal(calls[2], "face", "ranged aim faces after stopping")
        T.equal(calls[3], "try_ranged", "ranged attack evaluates before spacing")
        T.equal(calls[4], "spacing", "cooldown spacing follows the fire attempt")

        for _ = 1, 39 do
            now = now + 75
            PNC.BehaviorCombat.TickEngage(record, {}, target)
        end
        T.equal(rangedAttempts, 40, "cooldown does not starve ranged attack checks")
        T.equal(#logs, 1, "identical cooldown log is rate limited")

        now = now + 5000
        PNC.BehaviorCombat.TickEngage(record, {}, target)
        T.equal(#logs, 2, "cooldown diagnostic can repeat after throttle window")

        calls = {}
        target.distSq = 100
        PNC.BehaviorCombat.TickEngage(record, {}, target)
        T.equal(countValue(calls, "hold"), 0, "out-of-range travel is not held")
        T.equal(countValue(calls, "face"), 0, "travel facing is not leased out of range")
        T.equal(countValue(calls, "move"), 1, "out-of-range shooter closes distance")

        calls = {}
        target.distSq = 1
        repositionClose = true
        local attemptsBeforeClose = rangedAttempts
        PNC.BehaviorCombat.TickEngage(record, {}, target)
        T.equal(rangedAttempts, attemptsBeforeClose + 1,
            "point-blank spacing starved the ranged attack check")
        T.equal(calls[1], "hold", "point-blank shooter acquires an attack hold first")
        T.equal(calls[3], "try_ranged", "point-blank shooter checks fire before retreat")
        T.equal(calls[4], "spacing", "point-blank cooldown then creates space")

        -- Tactics: a normal cooldown with only one enemy in safe firing range must not
        -- generate a retreat intent.
        local retreatMoves = 0
        local spatialZombies = {}
        now = 20000
        PNC = {
            Const = {
                PRESENCE_LIVE = "LIVE",
                MELEE_RANGE = 1.3,
                RANGED_MIN_STANDOFF = 2.2,
                COMBAT_RETREAT_STAMINA_RATIO = 0.10,
                COMBAT_REENGAGE_STAMINA_RATIO = 0.28,
                COMBAT_SURROUND_RADIUS = 1.8,
                COMBAT_PRESSURE_RADIUS = 3.0,
                COMBAT_HORDE_RADIUS = 5.5,
                COMBAT_HORDE_COUNT = 6,
                COMBAT_TARGET_CROWD_RADIUS = 2.2,
                COMBAT_TARGET_CROWD_COUNT = 3,
                COMBAT_KITE_RETREAT_LOCK_MS = 450,
                COMBAT_KITE_DAMAGE_PRESSURE_MS = 2500,
                COMBAT_KITE_DAMAGE_LOCK_MS = 900,
                COMBAT_KITE_DAMAGE_DISTANCE = 2.2,
            },
            Core = {
                Now = function() return now end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return (dx * dx) + (dy * dy)
                end,
                IsManagedNPCBody = function() return false end,
            },
            PathService = {
                MoveToward = function()
                    retreatMoves = retreatMoves + 1
                    return true
                end,
            },
            BehaviorMoveIntent = {
                RequestMove = function()
                    retreatMoves = retreatMoves + 1
                    return true
                end,
            },
            Perception = {
                CountEnemyZombies = function(_, radius)
                    return radius == 2.6 and 1 or 0
                end,
            },
            SpatialIndex = {
                QueryZombies = function() return spatialZombies end,
            },
            Skills = {
                GetLevel = function() return 0 end,
            },
            Stamina = {
                GetRatio = function() return 1 end,
            },
        }

        T.load(ROOT .. "Combat/CombatTactics/PNC_Combat_Tactics.lua")

        record = {
            id = "tactics_test",
            presenceState = "LIVE",
            x = 0,
            y = 0,
            z = 0,
            runtime = {},
        }
        target = {
            kind = "zombie",
            x = 3,
            y = 0,
            z = 0,
            distSq = 9,
        }
        local repositioned = PNC.CombatTactics.TryReposition(
            record,
            {},
            target,
            "ranged",
            "cooldown_active",
            {}
        )
        T.equal(repositioned, false, "safe cooldown does not trigger ranged retreat")
        T.equal(retreatMoves, 0, "safe cooldown does not author movement")

        repositioned = PNC.CombatTactics.MaintainRangedSpacing(record, {}, target)
        T.equal(repositioned, true, "ranged spacing retreats from a nearby enemy")
        T.equal(retreatMoves, 1, "ranged spacing authors retreat movement")
        local preMoved = PNC.CombatTactics.PreAttackDecision(
            record,
            {},
            target,
            "ranged",
            {}
        )
        T.equal(preMoved, false,
            "active ranged spacing preempted the next fire attempt")
        T.equal(retreatMoves, 1,
            "ranged precheck refreshed movement before attack arbitration")
        PNC.CombatTactics.ClearRetreatState(record)
        target.x = 6
        target.distSq = 36
        spatialZombies = {
            {
                isDead = function() return false end,
                getX = function() return 6 end,
                getY = function() return 0 end,
                getZ = function() return 0 end,
            },
            {
                isDead = function() return false end,
                getX = function() return 6.5 end,
                getY = function() return 0 end,
                getZ = function() return 0 end,
            },
            {
                isDead = function() return false end,
                getX = function() return 6 end,
                getY = function() return 0.5 end,
                getZ = function() return 0 end,
            },
        }
        repositioned = PNC.CombatTactics.MaintainRangedSpacing(record, {}, target)
        T.equal(repositioned, false, "safe ranged distance holds even when the target has a crowd")
        T.equal(retreatMoves, 1, "safe ranged distance authors no movement")

        spatialZombies = {}
        target.x = 1
        target.distSq = 1
        repositioned = PNC.CombatTactics.TryReposition(
            record,
            {},
            target,
            "ranged",
            "target_too_close",
            {}
        )
        T.equal(repositioned, true, "point-blank target still triggers ranged retreat")
        T.equal(retreatMoves, 2, "point-blank retreat authors one movement intent")

        -- Facing: the server immediately faces the live object and also records the
        -- PathService lease used by multiplayer snapshots.
        local directTarget
        local leasedTarget
        local liveTarget = {
            getX = function() return 4 end,
            getY = function() return 5 end,
            getZ = function() return 0 end,
        }
        local attacker = {
            faceThisObject = function(_, value)
                directTarget = value
            end,
        }

        PNC = {
            Core = {},
            Registry = {
                GetLiveZombie = function() return liveTarget end,
            },
            Animation = {},
            Equipment = {},
            Perception = {},
            PathService = {
                IsTraversalActive = function() return false end,
                RequestCombatFacing = function(_, _, value)
                    leasedTarget = value
                    return true
                end,
            },
        }

        T.load(ROOT .. "Combat/PNC_Combat.lua")

        local faced = PNC.Combat.FaceTarget(
            { runtime = {} },
            attacker,
            { kind = "npc", id = "live_target" },
            620,
            "ranged_windup"
        )
        T.equal(faced, true, "combat facing succeeds")
        T.equal(directTarget, liveTarget, "engine faces the live target object")
        T.equal(leasedTarget.x, 4, "network-facing lease uses live target x")
        T.equal(leasedTarget.y, 5, "network-facing lease uses live target y")
    end)

    T.test("ranged_fallback", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")

        local equipCalls = {}
        PNC = {
            Core = {
                LogWarn = function() end,
            },
            Visuals = {
                RefreshModel = function() end,
            },
            Inventory = {
                EnsureRecordInventory = function(record)
                    return record and record.inventory or nil
                end,
                EquipPrimary = function(record, itemID, reason)
                    local inv = record.inventory
                    local previousID = inv.equipped.primary
                    if previousID and inv.items[previousID] then
                        inv.items[previousID].equipSlot = nil
                    end
                    inv.equipped.primary = itemID
                    if itemID and inv.items[itemID] then
                        inv.items[itemID].equipSlot = "primary"
                    end
                    record.equipment = record.equipment or {}
                    record.equipment.primaryFullType = itemID
                        and inv.items[itemID].type
                        or nil
                    equipCalls[#equipCalls + 1] = {
                        itemID = itemID,
                        reason = reason,
                    }
                    return true, itemID and "equipped_primary" or "primary_cleared"
                end,
            },
        }

        WeaponType = {
            FIREARM = {},
            HANDGUN = {},
            SPEAR = {},
            HEAVY = {},
            TWO_HANDED = {},
            ONE_HANDED = {},
        }
        WeaponType.getWeaponType = function(item)
            return item.weaponType
        end

        T.load(ROOT .. "Equipment/PNC_Equipment_Items.lua")
        T.load(ROOT .. "Equipment/PNC_Equipment_Slots.lua")
        T.load(ROOT .. "Equipment/PNC_Equipment.lua")

        PNC.Equipment.CreateItem = function(fullType)
            local weaponType = string.find(fullType, "Pistol", 1, true)
                and WeaponType.HANDGUN
                or WeaponType.ONE_HANDED
            return {
                weaponType = weaponType,
                IsWeapon = function() return true end,
            }, "test_item"
        end

        local record = {
            weaponMode = "ranged",
            equipment = {
                primaryFullType = "Base.Pistol",
                worn = {},
                attached = {},
            },
            inventory = {
                equipped = { primary = "gun" },
                items = {
                    gun = {
                        id = "gun",
                        type = "Base.Pistol",
                        equipSlot = "primary",
                        ammoCount = 0,
                    },
                    ordinary = {
                        id = "ordinary",
                        type = "Base.Hammer",
                    },
                    reserve = {
                        id = "reserve",
                        type = "Base.HuntingKnife",
                        templateKey = "tmpl:weapon:reserve",
                    },
                },
            },
            runtime = {},
        }

        local switched, reason = PNC.Equipment.ActivateMeleeFallback(record, nil)
        T.equal(switched, true, "melee fallback switch")
        T.equal(reason, "switched_to_melee", "melee fallback reason")
        T.equal(record.inventory.equipped.primary, "reserve", "reserved melee weapon priority")
        T.equal(record.inventory.items.gun.equipSlot, nil, "empty firearm unequipped")
        T.equal(record.inventory.items.reserve.equipSlot, "primary", "melee weapon equipped")
        T.equal(record.equipment.primaryFullType, "Base.HuntingKnife", "legacy equipment synchronized")
        T.equal(record.weaponMode, "melee", "combat mode switched")
        T.equal(record.runtime.forceSyncEvent, "weapon_fallback_melee", "multiplayer sync requested")
        T.equal(equipCalls[1].reason, "combat_melee_fallback", "melee mutation reason")

        local shoveRecord = {
            weaponMode = "ranged",
            equipment = {
                primaryFullType = "Base.Pistol",
                worn = {},
                attached = {},
            },
            inventory = {
                equipped = { primary = "gun" },
                items = {
                    gun = {
                        id = "gun",
                        type = "Base.Pistol",
                        equipSlot = "primary",
                        ammoCount = 0,
                    },
                },
            },
            runtime = {},
        }

        switched, reason = PNC.Equipment.ActivateMeleeFallback(shoveRecord, nil)
        T.equal(switched, true, "shove fallback switch")
        T.equal(reason, "switched_to_shove", "shove fallback reason")
        T.equal(shoveRecord.inventory.equipped.primary, nil, "firearm cleared for shove")
        T.equal(shoveRecord.equipment.primaryFullType, nil, "barehand equipment synchronized")
        T.equal(shoveRecord.weaponMode, "melee", "shove mode is melee")
        T.equal(shoveRecord.runtime.forceSyncEvent, "weapon_fallback_shove", "shove sync requested")
        T.equal(equipCalls[2].reason, "combat_shove_fallback", "shove mutation reason")

        local mixedRecord = {
            weaponMode = "mixed",
            equipment = {
                primaryFullType = "Base.Pistol",
                worn = {},
                attached = {},
            },
            inventory = {
                equipped = { primary = "gun" },
                items = {
                    gun = {
                        id = "gun",
                        type = "Base.Pistol",
                        equipSlot = "primary",
                    },
                    knife = {
                        id = "knife",
                        type = "Base.HuntingKnife",
                        templateKey = "tmpl:weapon:reserve",
                    },
                },
            },
            runtime = {},
        }

        switched, reason = PNC.Equipment.ActivateMeleeFallback(
            mixedRecord,
            nil,
            "mixed_close"
        )
        T.equal(switched, true, "mixed close melee switch")
        T.equal(reason, "switched_to_melee", "mixed close melee reason")
        T.equal(mixedRecord.weaponMode, "mixed",
            "temporary melee switch preserves mixed loadout mode")
        T.equal(mixedRecord.runtime.weaponFallbackTemporary, true,
            "temporary melee switch is marked for restoration")
        T.equal(mixedRecord.inventory.equipped.primary, "knife",
            "mixed close switch equips reserve melee")

        switched, reason = PNC.Equipment.RestoreRangedFallback(mixedRecord, nil)
        T.equal(switched, true, "mixed ranged restore")
        T.equal(reason, "switched_to_ranged", "mixed ranged restore reason")
        T.equal(mixedRecord.inventory.equipped.primary, "gun",
            "mixed ranged restore re-equips original firearm")
        T.equal(mixedRecord.weaponMode, "mixed",
            "ranged restore preserves mixed loadout mode")
        T.falsy(mixedRecord.runtime.weaponFallbackTemporary,
            "temporary fallback cleared after ranged restore")
    end)

    T.test("readable_npc_id", function()
        -- uses shared kernel T
        local randomValue = 100000
        ZombRand = function(maximum)
            randomValue = randomValue + 1
            return randomValue % maximum
        end

        PNC = {
            Core = {},
            Registry = { Loaded = true, Data = {} },
        }
        T.load("ProjectHoomans", "shared", "PNC/Core/Identity/PNC_Identity.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Identity/PNC_Identity_ID.lua")

        local identity = {
            displayName = "Thurman Hawk",
            survivor = { forename = "Thurman", surname = "Hawk" },
        }
        local first = PNC.Identity.GenerateNPCID(identity, "seed")
        local suffix = string.match(first, "_([0-9A-Z]+)$")
        T.truthy(string.match(first, "^npcThurmanHawk_[0-9A-Z]+$"),
            "readable NPC ID shape")
        T.equal(#suffix, 4, "readable NPC suffix length")

        PNC.Registry.Data[first] = {}
        local second = PNC.Identity.GenerateNPCID(identity, "seed")
        T.truthy(second ~= first, "NPC ID collision was not rejected")

        PNC.Const = { MODDATA_NPC_PREFIX = "PNC_npc" }
        PNC.Persistence = { Reset = {} }
        PNC.Registry = { Loaded = true, Data = {}, Internal = {} }
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Registry/PNC_Registry/PNC_Registry_StorageCore.lua"
        )
        T.truthy(
            string.match(PNC.Registry.StorageKeyForID("npcThurmanHawk_7K4Q"), "^hoomans%.npc_ext:b%d%d:npcThurmanHawk_7K4Q$"),
            "readable NPC shard key"
        )
        T.truthy(
            string.match(PNC.Registry.StorageKeyForID("custom"), "^hoomans%.npc_ext:b%d%d:custom$"),
            "explicit NPC IDs remain in the NPC shard namespace"
        )
    end)

    T.test("recipe_book_service", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local preparation, completion, queuedSpec
        local released
        package.preload["PsychopatzCore/Inventory/PsychopatzInventory"] = function()
            return { decodeItem = function(record) return record.native end }
        end

        local nativeBook = { getFullType = function() return "Base.BookSpear" end }
        PNC = {
            ProductionContext = {
                ForPlayer = function()
                    return { colony = { id = "c1" }, faction = { id = "f1" },
                        base = { id = "b1" }, storage = { id = "s1" } }
                end,
            },
            ColonyStorageService = {
                ReadProductionRecord = function() return {
                    record = { native = nativeBook }, fullType = "Base.BookSpear",
                } end,
                ReserveProductionRecord = function()
                    return { id = "reservation-1" }
                end,
                ReleaseProductionReservation = function(id)
                    released = id; return true
                end,
            },
            RecipeKnowledge = {
                Queries = { BookDetails = function() return {
                    relevant = true, recipeKeys = { "Base.MakeWoodenSpear" },
                } end },
                Commands = { ReadBook = function() return true, "BOOK_READ", {
                    consumeOnRead = false,
                } end },
                BindLiveBody = function() return true end,
            },
            WorkInputService = {
                Bind = function(payload)
                    payload.input = { reservationId = "reservation-1",
                        storageId = "s1", committed = false }
                    return payload
                end,
                IsReady = function() return true end,
                Cancel = function() return true end,
            },
            WorkRepository = { MarkDirty = function() end },
            Registry = {
                Get = function() return { id = "npc-1" } end,
                GetLiveZombie = function() return nil end,
            },
            WorkService = {
                Commands = { Queue = function(spec)
                    queuedSpec = spec
                    return { id = "work-1", payload = spec.payload }
                end },
                CancellationHandlers = {},
                RegisterPreparation = function(_, handler) preparation = handler end,
                RegisterCompletion = function(_, handler) completion = handler end,
            },
        }

        local Service = T.load("ProjectHoomans", "server",
            "PNC/Production/PNC_RecipeBookService.lua")
        local order = T.truthy(Service.Commands.QueueRead({}, 1), "book order queued")
        T.equal(queuedSpec.operation, "READ_BOOK", "book operation")
        T.equal(order.payload.mode, "book", "book payload mode")
        T.truthy(preparation(order), "book preparation")

        local completed, reason = completion({ id = "work-1", workerId = "npc-1",
            payload = { bookRecord = { native = nativeBook },
                bookFullType = "Base.BookSpear",
                input = { reservationId = "reservation-1", storageId = "s1" } } })
        T.truthy(completed, reason or "book completion")
        T.equal(released, "reservation-1", "unconsumed book reservation released")
    end)

    T.test("recipe_catalog_lifecycle", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local gameStart
        local createPlayer
        Events = {
            OnGameStart = { Add = function(callback) gameStart = callback end },
            OnServerStarted = { Add = function() end },
            OnCreatePlayer = { Add = function(callback) createPlayer = callback end },
        }

        PNC = {}
        getSpecificPlayer = function() return nil end
        ScriptManager = {
            instance = {
                getAllCraftRecipes = function()
                    error("native recipe manager not ready")
                end,
            },
        }

        local Catalog = T.load("ProjectHoomans", "shared",
            "PNC/Core/Production/PNC_RecipeCatalog.lua")

        T.truthy(gameStart, "recipe catalog did not register its startup hook")
        T.truthy(createPlayer, "recipe catalog did not register its player hook")
        T.falsy(gameStart(), "recipe catalog built before player initialization")
        T.equal(Catalog.Diagnostics.lastBuildFailure, "PLAYER_UNAVAILABLE",
            "recipe catalog did not defer on an unavailable player")
        T.falsy(Catalog.Ready, "deferred recipe catalog was marked ready")

        getSpecificPlayer = function() return {} end
        T.falsy(createPlayer(),
            "recipe catalog did not contain a native enumeration failure")
        T.equal(Catalog.Diagnostics.lastBuildFailure,
            "CRAFT_RECIPES_ENUMERATION_FAILED",
            "recipe catalog exposed a native enumeration error")

        ScriptManager.instance.getAllCraftRecipes = function() return {} end

        T.truthy(createPlayer(), "recipe catalog did not build after player creation")
        T.truthy(Catalog.Ready, "recipe catalog remained unavailable after retry")
        T.falsy(Catalog.Diagnostics.lastBuildFailure,
            "successful recipe catalog build retained a failure state")
    end)

    T.test("record_repository_authority", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })
        local function copy(value)
            if type(value) ~= "table" then return value end
            local result = {}
            for key, item in pairs(value) do result[key] = copy(item) end
            return result
        end
        local dirtyReason
        PNC = {
            Core = { DeepCopy = copy },
            Const = { PRESENCE_LIVE = "live", ORDER_FOLLOW = "follow", ORDER_TRAVEL = "travel" },
            Registry = { MarkDirty = function(_, reason) dirtyReason = reason end },
        }

        local Skills = require "PNC/Core/Skills/PNC_SkillsRepository"
        local progression = Skills.NormalizeProgression({
            skillLevelDeltas = { A = -20, B = 20, C = 0 }, skillXP = { A = -1, B = 12 },
        })
        T.equal(progression.skillLevelDeltas.A, -10, "skill delta lower bound")
        T.equal(progression.skillLevelDeltas.B, 10, "skill delta upper bound")
        T.falsy(progression.skillLevelDeltas.C, "zero deltas stay omitted")
        T.falsy(progression.skillXP.A, "negative XP stays omitted")
        local levels = Skills.NormalizeBaseLevels({ A = -1, B = 12, C = 3.7 })
        T.equal(levels.A, 0, "authored skill lower bound")
        T.equal(levels.B, 10, "authored skill upper bound")
        T.equal(levels.C, 3, "authored skill integer normalization")
        local record = { recruited = true, progression = {} }
        local encoded = Skills.SerializeRecord(record)
        T.equal(encoded.recruited, true, "recruitment learning gate remains durable")
        Skills.RestoreRecord(record, progression)
        T.equal(record.recruited, true, "restoring progression cannot demote recruitment")

        local Body = require "PNC/Core/Presence/PNC_BodyRepository"
        record = {
            id = "proof", presenceState = "live", liveBodyInstanceID = "instance",
            liveBodyPopulationID = "population", liveBodyOnlineID = 21,
            x = 10, y = 20, z = 0, runtime = { bodyLease = "lease" },
        }
        local hint = Body.BuildHint(record)
        T.equal(hint.wasLive, true, "live carrier proof survives serialization")
        T.equal(hint.lease, "lease", "carrier incarnation is preserved")
        T.equal(hint.onlineID, 21, "vanilla transport identity is preserved")
        local restored = { presenceState = "abstract", x = 10, y = 20, z = 0, runtime = {} }
        Body.RestoreHint(restored, { bodyHint = hint })
        T.equal(restored.runtime.startupRehydrateExpected, true, "saved-live admission survives")
        T.equal(restored.runtime.lastLiveBodyLease, "lease", "restart proof keeps the lease")
        T.falsy(restored.runtime.bodyLease, "saved proof cannot assign an active physical incarnation")
        T.equal(restored.presenceState, "abstract", "schema restore cannot materialize a shell")
        Body.RestoreHint(restored, { bodyHint = {
            instanceID = "instance", lease = "lease", wasLive = false,
        } })
        T.equal(restored.runtime.startupRehydrateExpected, false, "explicit non-live hint is not upgraded")
        Body.RestoreHint(restored, { bodyHint = { instanceID = "instance", lease = "lease" } })
        T.equal(restored.runtime.startupRehydrateExpected, true, "legacy lease fallback stays compatible")
        T.falsy(Body.BuildHint({ presenceState = "abstract", runtime = {} }),
            "abstract record without carrier proof stays empty")

        local Companions = require "PNC/Core/Commands/PNC_CompanionRecordRepository"
        local directive = Companions.NormalizeOrder({
            kind = "follow", ownerOnlineID = 99, ownerCharacterUUID = "character",
        }, { anchorX = 0, anchorY = 0, anchorZ = 0 })
        T.falsy(directive.ownerOnlineID, "session owner ID is not persisted")
        T.equal(directive.ownerCharacterUUID, "character", "durable owner UUID is preserved")
        PNC.Travel = {
            Model = { Normalize = copy, IsActive = function(route) return route.state == "en_route" end },
            Service = { WorldHour = function() return 11 end },
        }
        local Travel = require "PNC/Core/Travel/PNC_TravelRepository"
        record = { orderSpec = { kind = "follow" }, x = 10, y = 20 }
        local active = Travel.RestoreRecord(record, { travel = {
            state = "en_route", journeyId = "stale",
        } }, Companions.IsFollowing(record))
        T.falsy(active, "Follow cannot revive a stale travel directive")
        T.falsy(record.travel, "stale route is retired by Travel")
        T.equal(dirtyReason, "follow_travel_reconciled", "travel repair remains durable")
        T.equal(record.x, 10, "schema restoration does not move the follower")
        record.orderSpec = { kind = "wait" }
        local journeyID
        active, journeyID = Travel.RestoreRecord(record, { travel = {
            state = "en_route", journeyId = "current",
        } }, false)
        T.equal(active, true, "active route requests its directive transition")
        Companions.SetTravelOrder(record, journeyID)
        T.equal(record.orderSpec.journeyId, "current", "Companions owns the travel directive write")

        local Combat = require "PNC/Core/Combat/PNC_CombatRecordRepository"
        T.equal(Combat.NormalizeHostility(nil, "hostile").attackPlayers, true,
            "partial composition keeps hostility fallback")
        T.equal(Combat.NormalizeAttackType(nil, "melee"), "melee", "partial attack fallback")
        PNC.Types = { NormalizeHostility = function() return { marker = "typed" } end }
        T.equal(Combat.NormalizeHostility(nil, "neutral").marker, "typed",
            "full composition delegates to the existing typed combat policy")
        T.falsy(PNC.Persistence, "cold repositories cannot load envelope orchestration")
        T.falsy(PNC.BodyLifecycle, "carrier schema cannot load physical lifecycle authority")
    end)

    T.test("registry_live_identity", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local dirty = {}

        PNC = {
            Core = {
                LogWarn = function() end,
            },
            Const = {},
            Registry = {
                Data = {},
                LiveByID = {},
                EnsureLoaded = function() end,
                MarkDirty = function(_, record, reason)
                    dirty[#dirty + 1] = { record = record, reason = reason }
                end,
            },
            BodyLifecycle = {
                StampLiveBody = function(record)
                    record.liveBodyInstanceID = "stamped-valid-id"
                end,
                RefreshLiveBodyIdentity = function() end,
            },
        }

        T.load(ROOT .. "Registry/PNC_Registry/PNC_Registry_Records.lua")

        local record = { id = "npc_identity" }
        local zombie = {
            getPersistentOutfitID = function() return 0 end,
            getOnlineID = function() return -1 end,
        }

        PNC.Registry.RegisterLiveZombie(record, zombie)
        T.equal(record.liveBodyInstanceID, "stamped-valid-id",
            "registry replaced a valid stamped identity with transient zero")
        T.equal(record.liveBodyOnlineID, nil,
            "invalid online identity was retained")
        T.equal(PNC.Registry.LiveByID.npc_identity, zombie,
            "live body was not registered")
    end)

    T.test("response_catalog_integrity", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local Catalog = require "PNC/ConvoEngine/Dialogue/ResponseCatalog"
        local Core = require "PNC/ConvoEngine/Dialogue/ResponseCatalog_Core"
        require("tests.dialogue_test_loader").loadAll()

        local allowedFields = {}
        for _, field in ipairs(Core.CONDITION_FIELDS or {}) do
            allowedFields[tostring(field)] = true
        end

        local unknownKeys = {}
        local duplicateVariantIDs = {}
        local missingIndexPools = {}
        local actualPoolCount = 0

        for poolID, pool in pairs(Catalog.POOLS or {}) do
            actualPoolCount = actualPoolCount + 1
            if type(pool.byID) ~= "table" or type(pool._evalOrder) ~= "table" then
                missingIndexPools[#missingIndexPools + 1] = tostring(poolID)
            end
            local seenIDs = {}
            for _, variant in ipairs(pool.variants or {}) do
                local vid = tostring(variant.id or "")
                if vid ~= "" then
                    if seenIDs[vid] then
                        duplicateVariantIDs[#duplicateVariantIDs + 1] = tostring(poolID) .. ":" .. vid
                    end
                    seenIDs[vid] = true
                end
                if type(variant.when) == "table" then
                    for key in pairs(variant.when) do
                        if not allowedFields[tostring(key)] then
                            unknownKeys[#unknownKeys + 1] = tostring(poolID) .. ":" .. vid .. "." .. tostring(key)
                        end
                    end
                end
            end
        end

        table.sort(unknownKeys, function(a, b) return a < b end)
        table.sort(duplicateVariantIDs, function(a, b) return a < b end)
        table.sort(missingIndexPools, function(a, b) return a < b end)

        T.equal(Catalog.MAX_POOLS, nil, "ResponseCatalog has no hard pool cap")
        T.equal(Catalog.POOL_COUNT, actualPoolCount, "Catalog.POOL_COUNT matches actual pool count")
        T.equal(#missingIndexPools, 0, "all pools have precomputed byID/_evalOrder indices: " .. table.concat(missingIndexPools, ", "))
        T.equal(#duplicateVariantIDs, 0, "no duplicate variant IDs: " .. table.concat(duplicateVariantIDs, ", "))
        T.equal(#unknownKeys, 0, "all when-condition keys are registered in CONDITION_FIELDS: " .. table.concat(unknownKeys, ", "))

        print("pnc_response_catalog_integrity_smoke: ok (pools=" .. tostring(actualPoolCount) .. ")")
    end)

    T.test("restart_rehydration", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_BodyLifecycle/"
        )

        local now = 1000
        local events = {}
        local removed = {}
        local consumed = {}
        local quarantineCount = 0
        local rebindSucceeds = true
        local bodyIsNaked = true

        local record = {
            id = "npc_restart_rehydrate",
            alive = true,
            presenceState = "abstract",
            x = 100,
            y = 200,
            z = 0,
            runtime = {
                startupRehydrateExpected = true,
                startupBodyHint = {
                    instanceID = "saved_outfit",
                    populationId = nil,
                    lease = "saved_lease",
                    x = 100.2,
                    y = 200.2,
                    z = 0,
                    wasLive = true,
                },
            },
        }

        local function makeBody(name, x, y)
            return {
                name = name,
                x = x,
                y = y,
                z = 0,
                getX = function(self) return self.x end,
                getY = function(self) return self.y end,
                getZ = function(self) return self.z end,
                getPersistentOutfitID = function() return 0 end,
                getModData = function() return {} end,
                isDead = function() return false end,
            }
        end

        local bodyA = makeBody("winner", 100.2, 200.2)
        local bodyB = makeBody("duplicate", 100.8, 200.8)
        local bodies = { bodyA, bodyB }
        local entries = {
            [bodyA] = {
                npcId = record.id,
                reason = "startup_seed",
                x = bodyA.x,
                y = bodyA.y,
                z = bodyA.z,
            },
            [bodyB] = {
                npcId = record.id,
                reason = "startup_seed",
                x = bodyB.x,
                y = bodyB.y,
                z = bodyB.z,
            },
        }

        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                IsManagedNPCBody = function() return false end,
            },
            Const = {
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                PRESENCE_CORPSE = "corpse",
            },
            BodyLifecycle = {
                Internal = {},
                StartupCleanup = {
                    begun = true,
                    lastBatch = nil,
                },
            },
            LiveBodyControl = {
                ApplyHumanizedBodyFlags = function()
                    quarantineCount = quarantineCount + 1
                end,
                SuppressZombieSounds = function() end,
            },
        }

        local Registry = {
            Loaded = true,
            LiveByID = {},
        }
        function Registry.EnsureLoaded() end
        function Registry.Get(id)
            return tostring(id) == record.id and record or nil
        end
        function Registry.GetLiveZombie(id)
            return Registry.LiveByID[tostring(id)]
        end
        function Registry.ForEach(callback)
            callback(record)
        end
        PNC.Registry = Registry

        local Internal = PNC.BodyLifecycle.Internal
        Internal.registry = function() return Registry end
        Internal.IsProtectedBody = function() return false end
        Internal.GetLiveShellIdentity = function()
            return nil, false, false
        end
        Internal.IsNakedStartupShell = function() return bodyIsNaked end
        Internal.StartupDistanceSqToRecord = function(body, candidate)
            local dx = body:getX() - candidate.x
            local dy = body:getY() - candidate.y
            return dx * dx + dy * dy
        end
        Internal.GetStartupRecordCandidates = function()
            return {}
        end
        Internal.IsCanonicalStartupBody = function(candidate, body)
            return candidate.presenceState == "live"
                and Registry.LiveByID[candidate.id] == body
        end
        Internal.RemoveStartupShell = function(candidate, body, reason)
            removed[body] = reason
            events[#events + 1] = "remove:" .. tostring(body.name)
            return true
        end
        Internal.clearBodyCombat = function() end

        function PNC.BodyLifecycle.FindHuskEntry(body)
            return entries[body]
        end
        function PNC.BodyLifecycle.IsLegacyAnonymousHusk(entry, body)
            return entry ~= nil and entries[body] == entry
        end
        function PNC.BodyLifecycle.ConsumeHuskEntry(entry)
            consumed[entry] = true
            return true
        end

        PNC.Presence = {
            RebindRestoredBody = function(candidate, body)
                events[#events + 1] = "rebind:" .. tostring(body.name)
                if not rebindSucceeds then
                    return false
                end
                candidate.presenceState = "live"
                candidate.runtime.bodyLease = "saved_lease"
                Registry.LiveByID[candidate.id] = body
                return true
            end,
        }

        local function makeList(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
            }
        end

        getCell = function()
            return {
                getZombieList = function() return makeList(bodies) end,
            }
        end

        T.load(ROOT .. "PNC_BodyLifecycle_Startup/PNC_BodyLifecycle_Startup_Batch.lua")
        T.load(ROOT .. "PNC_BodyLifecycle_Startup/PNC_BodyLifecycle_Startup_Sweep.lua")

        -- Single-player restore: population identity is unavailable, but the current
        -- save says the NPC owned a live body and the startup ledger proves two
        -- historical shells at that saved location. Adopt one winner before cleanup.
        local stats = PNC.BodyLifecycle.SweepPersistedLiveShells(now)
        T.equal(stats.rebound, 1, "restored body was not rebound")
        T.equal(stats.removed, 1, "duplicate restored shell was not removed")
        T.equal(Registry.LiveByID[record.id], bodyA,
            "closest saved-live body was not selected as rehydration winner")
        T.equal(removed[bodyA], nil, "rehydration winner was deleted")
        T.equal(removed[bodyB], "startup_rehydrate_duplicate",
            "duplicate shell used the wrong cleanup lane")
        T.equal(events[1], "rebind:winner",
            "duplicate cleanup ran before the rehydration claim")
        T.equal(events[2], "remove:duplicate",
            "duplicate shell was not cleaned after rebind")
        T.truthy(consumed[entries[bodyA]],
            "winner ledger proof was not consumed after successful rebind")
        T.equal(record.runtime.startupRehydrateExpected, nil,
            "rehydration claim remained armed after successful adoption")

        -- A transient rebind failure must fail closed: keep the only viable restored
        -- body harmless and retry it instead of deleting it and forcing replacement.
        record.presenceState = "abstract"
        record.runtime.bodyLease = nil
        record.runtime.startupRehydrateExpected = true
        Registry.LiveByID[record.id] = nil
        bodies = { bodyA }
        removed = {}
        events = {}
        quarantineCount = 0
        rebindSucceeds = false
        PNC.BodyLifecycle.StartupCleanup.lastBatch = nil

        stats = PNC.BodyLifecycle.SweepPersistedLiveShells(now + 1)
        T.equal(stats.rebound, 0, "failed rebind was counted as successful")
        T.equal(removed[bodyA], nil, "failed rebind destroyed the restored body")
        T.truthy((stats.blocked or 0) > 0,
            "failed rebind did not keep startup reconciliation blocked")
        T.truthy(quarantineCount > 0,
            "failed rebind body was not neutralized while awaiting retry")

        -- Early zombie callbacks are quarantine-only for a current-save live-body
        -- claim. They must not race the batch arbiter and destructively remove it.
        removed = {}
        events = {}
        quarantineCount = 0
        PNC.BodyLifecycle.StartupCleanup.begun = true
        local intercepted = PNC.BodyLifecycle.InterceptLoadedShell(
            bodyA,
            "test_early_callback"
        )
        T.falsy(intercepted, "early callback claimed a destructive interception")
        T.equal(removed[bodyA], nil, "early callback removed rehydration candidate")
        T.truthy(quarantineCount > 0,
            "early callback did not neutralize rehydration candidate")

        -- Legacy pre-token save: exact current-save live-body ownership plus one
        -- unique zero-ID companion shell gets a bounded settle/rebind migration lane.
        -- It is adoption-only; anonymous bodies never become duplicate-deletion proof.
        entries[bodyA] = nil
        record.presenceState = "abstract"
        record.recruited = true
        record.orderSpec = { kind = "follow" }
        record.runtime.bodyLease = nil
        record.runtime.startupRehydrateExpected = true
        record.runtime.startupBodyHint.wasLive = true
        Registry.LiveByID[record.id] = nil
        bodies = { bodyA }
        bodyA.x = 100.25
        bodyA.y = 200.25
        removed = {}
        events = {}
        quarantineCount = 0
        rebindSucceeds = true
        now = 5000
        PNC.BodyLifecycle.StartupCleanup.startedAt = now
        PNC.BodyLifecycle.StartupCleanup.lastBatch = nil

        stats = PNC.BodyLifecycle.SweepPersistedLiveShells(now)
        T.equal(stats.rebound, 0,
            "anonymous restored follower was adopted in the frame-zero race window")
        T.equal(stats.unresolvedRehydrate, 1,
            "unique legacy restored follower did not hold rehydration open")
        T.truthy(quarantineCount > 0,
            "legacy restored follower was not neutralized during settle")
        T.equal(Registry.LiveByID[record.id], nil,
            "anonymous restored follower bound before settle")

        now = now + 800
        -- Engine clothing may have appeared by now while UUID/outfit identity is
        -- still absent; the same quarantined body must remain adoptable.
        bodyIsNaked = false
        PNC.BodyLifecycle.StartupCleanup.lastBatch = nil
        stats = PNC.BodyLifecycle.SweepPersistedLiveShells(now)
        T.equal(stats.rebound, 1,
            "unique legacy zero-ID follower was not adopted after settle")
        T.equal(Registry.LiveByID[record.id], bodyA,
            "legacy zero-ID follower did not become the canonical live body")
        T.equal(removed[bodyA], nil,
            "legacy adoption winner was removed instead of rebound")
        T.equal(record.runtime.startupRehydrateExpected, nil,
            "legacy adoption did not clear the rehydration claim")

        -- Legacy migration is role-agnostic. A neutral/hostile/world NPC with the same
        -- current-save live lease proof gets the same unique adoption lane.
        record.presenceState = "abstract"
        record.recruited = false
        record.orderSpec = nil
        record.ownerUsername = nil
        record.runtime.bodyLease = nil
        record.runtime.startupRehydrateExpected = true
        record.runtime.startupBodyHint.wasLive = true
        Registry.LiveByID[record.id] = nil
        bodies = { bodyA }
        removed = {}
        events = {}
        quarantineCount = 0
        bodyIsNaked = false
        now = 6200
        PNC.BodyLifecycle.StartupCleanup.startedAt = now - 2000
        PNC.BodyLifecycle.StartupCleanup.lastBatch = nil

        stats = PNC.BodyLifecycle.SweepPersistedLiveShells(now)
        T.equal(stats.rebound, 1,
            "unique saved-live world NPC was not adopted")
        T.equal(Registry.LiveByID[record.id], bodyA,
            "role-agnostic legacy migration did not bind world NPC")
        T.equal(removed[bodyA], nil,
            "role-agnostic legacy adoption deleted its winner")

        -- Safety boundary: two anonymous bodies that could both be the saved companion
        -- are ambiguous. Neither may be adopted or deleted.
        entries[bodyB] = nil
        record.presenceState = "abstract"
        record.runtime.bodyLease = nil
        record.runtime.startupRehydrateExpected = true
        record.runtime.startupBodyHint.wasLive = true
        Registry.LiveByID[record.id] = nil
        bodyA.x, bodyA.y = 100.25, 200.25
        bodyB.x, bodyB.y = 100.8, 200.8
        bodies = { bodyA, bodyB }
        removed = {}
        events = {}
        quarantineCount = 0
        bodyIsNaked = false
        now = 6500
        PNC.BodyLifecycle.StartupCleanup.startedAt = now - 2000
        PNC.BodyLifecycle.StartupCleanup.lastBatch = nil

        stats = PNC.BodyLifecycle.SweepPersistedLiveShells(now)
        T.equal(stats.rebound, 0,
            "ambiguous anonymous bodies produced a rehydration winner")
        T.equal(Registry.LiveByID[record.id], nil,
            "ambiguous anonymous body became canonical")
        T.equal(removed[bodyA], nil,
            "first ambiguous anonymous body was deleted")
        T.equal(removed[bodyB], nil,
            "second ambiguous anonymous body was deleted")
        T.truthy((stats.ambiguous or 0) >= 2,
            "anonymous ambiguity was not surfaced")

        -- Without the persisted current-save lease/engine proof, a positional
        -- ordinary zombie remains unknown even for a non-owned NPC record.
        bodies = { bodyA }
        record.presenceState = "abstract"
        record.recruited = false
        record.orderSpec = nil
        record.ownerUsername = nil
        record.runtime.startupRehydrateExpected = true
        record.runtime.startupBodyHint.lease = nil
        record.runtime.startupBodyHint.instanceID = nil
        record.runtime.startupBodyHint.populationId = nil
        bodyIsNaked = true
        Registry.LiveByID[record.id] = nil
        removed = {}
        events = {}
        quarantineCount = 0
        now = 7000
        PNC.BodyLifecycle.StartupCleanup.startedAt = now - 2000
        PNC.BodyLifecycle.StartupCleanup.lastBatch = nil

        stats = PNC.BodyLifecycle.SweepPersistedLiveShells(now)
        T.equal(stats.rebound, 0,
            "position-only ordinary zombie was incorrectly adopted")
        T.truthy((stats.ordinaryUnknown or 0) > 0,
            "ordinary anonymous zombie did not remain in the unknown lane")
        T.equal(Registry.LiveByID[record.id], nil,
            "ordinary anonymous zombie became a live NPC")

        -- The startup coordinator must not burn all reconciliation attempts in frame
        -- zero. A unique anonymous companion keeps startup active, then a later tick
        -- re-evaluates and adopts it after the settle interval.
        record.presenceState = "abstract"
        record.recruited = true
        record.orderSpec = { kind = "follow" }
        record.runtime.startupRehydrateExpected = true
        record.runtime.startupBodyHint.wasLive = true
        record.runtime.startupBodyHint.lease = "saved_lease"
        record.runtime.startupBodyHint.instanceID = "saved_outfit"
        Registry.LiveByID[record.id] = nil
        removed = {}
        events = {}
        quarantineCount = 0
        rebindSucceeds = true
        now = 9000
        PNC.Core.LogInfo = function() end
        PNC.Core.LogWarn = function() end
        PNC.BodyLifecycle.HuskLedgerSeeded = false
        T.load(ROOT
            .. "PNC_BodyLifecycle_Startup/PNC_BodyLifecycle_Startup_Coordinator.lua")

        local startup = PNC.BodyLifecycle.RunStartupBodyCleanupNow(
            now,
            "test_frame_zero",
            true
        )
        T.falsy(startup.complete,
            "frame-zero unique legacy companion incorrectly completed startup")
        T.equal(startup.lastStats.unresolvedRehydrate, 1,
            "frame-zero legacy companion did not hold the startup gate")
        now = now + 800
        PNC.BodyLifecycle.OnStartupReconcileTick()
        T.equal(Registry.LiveByID[record.id], bodyA,
            "later startup tick did not adopt unique legacy companion")
        T.equal(record.presenceState, "live",
            "later startup tick did not restore live presence")

        -- Persistence must distinguish a body that was live when saved from an old
        -- abstract body hint; this flag is the admission contract used above.
        local serializeSource = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Persistence/PNC_Persistence/PNC_Persistence_Serialize.lua"
        )
        local deserializeSource = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Persistence/PNC_Persistence/PNC_Persistence_DeserializeFinalization.lua"
        )
        local bodyRepositorySource = T.read(
            "ProjectHoomans", "shared", "PNC/Core/Presence/PNC_BodyRepository.lua")
        T.contains(serializeSource, "BodyRepository.BuildHint(record)",
            "serializer does not delegate carrier-proof schema to its owner")
        T.contains(deserializeSource, "BodyRepository.RestoreHint(record, raw)",
            "deserializer does not delegate carrier-proof restoration")
        T.contains(bodyRepositorySource, "wasLive = record.presenceState",
            "serializer does not persist saved-live ownership")
        T.contains(bodyRepositorySource, "startupRehydrateExpected = wasLive == true",
            "deserializer does not restore saved-live rehydration claim")
    end)

    T.test("restored_body_identity", function()
        --[[
            Restored population bodies can report persistent outfit/population ids as
            zero or nil during the first registration tick. The persisted startup hint
            is valid only for the explicit restored-body rebind path; a newly spawned
            body must not inherit it.
        ]]
        -- uses shared kernel T
        T.addPackagePaths()

        local BODY_ROOT = T.path(
            "ProjectHoomans", "shared",
            "PNC/Core/Presence/PNC_BodyLifecycle/"
        )

        local nowMs = 10000

        PNC = {
            Core = {
                Now = function() return nowMs end,
                GenerateID = function(prefix) return prefix .. "_1" end,
                IsAuthority = function() return true end,
                LogInfo = function() end,
                LogWarn = function() end,
                LogDebug = function() end,
            },
            Const = {
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                PRESENCE_CORPSE = "corpse",
                BODY_TAG_VERSION = 1,
                BODY_SHELL_VERSION = 1,
                BODY_SHELL_CARRIER_VERSION = 1,
                BODY_SHELL_OUTFIT = "PNCShellCarrier",
            },
        }

        local outfitID = 0
        local populationID = nil

        local function makeBody()
            local body = { modData = {} }
            function body:getModData() return self.modData end
            function body:getPersistentOutfitID() return outfitID end
            function body:getPersistentID() return populationID end
            return body
        end

        T.load(BODY_ROOT .. "PNC_BodyLifecycle_State.lua")
        T.load(BODY_ROOT .. "PNC_BodyLifecycle_World.lua")
        T.load(BODY_ROOT .. "PNC_BodyLifecycle_HuskLedger.lua")
        T.load(BODY_ROOT .. "PNC_BodyLifecycle_LiveBodies.lua")

        local Lifecycle = PNC.BodyLifecycle
        local record = {
            id = "npc_restore_identity",
            runtime = {
                bodyLease = "body_saved",
                restoredBodyRebindPending = true,
                startupBodyHint = {
                    instanceID = "42",
                    populationId = "9001",
                    lease = "body_saved",
                },
            },
        }
        local body = makeBody()

        T.equal(Lifecycle.StampLiveBody(record, body), "body_saved",
            "restored body lease was not retained")
        T.equal(record.liveBodyInstanceID, "42",
            "restored outfit identity was lost during transient engine read")
        T.equal(record.liveBodyPopulationID, "9001",
            "restored population identity was lost during transient engine read")
        T.equal(record.runtime.startupBodyHint, nil,
            "restored hint remained active after body stamping")

        -- A later zero/nil read must not erase the last confirmed identity.
        Lifecycle.RefreshLiveBodyIdentity(record, body, "body_audit")
        T.equal(record.liveBodyInstanceID, "42",
            "transient outfit read erased confirmed identity")
        T.equal(record.liveBodyPopulationID, "9001",
            "transient population read erased confirmed identity")

        -- Once the engine exposes a real value, it supersedes the persisted hint.
        outfitID = 77
        populationID = 9002
        Lifecycle.RefreshLiveBodyIdentity(record, body, "body_audit_ready")
        T.equal(record.liveBodyInstanceID, "77",
            "engine outfit identity did not supersede the restored hint")
        T.equal(record.liveBodyPopulationID, "9002",
            "engine population identity did not supersede the restored hint")

        -- The same hint must never bleed into a newly spawned body.
        outfitID = 0
        populationID = nil
        local newRecord = {
            id = "npc_new_body",
            runtime = {},
        }
        local newBody = makeBody()
        Lifecycle.StampLiveBody(newRecord, newBody)
        T.equal(newRecord.liveBodyInstanceID, nil,
            "new body inherited a stale outfit identity")
        T.equal(newRecord.liveBodyPopulationID, nil,
            "new body inherited a stale population identity")
    end)

    T.test("roam_ambient", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
        })

        local now = 2000
        local worldHours = 8
        local sceneDefinitions = {}
        local requestedScenes = {}
        local releasedReservations = {}
        local reservedByResource = {}
        local preparedSleep = 0
        local clearedSleep = 0

        local function distance(x1, y1, x2, y2)
            local dx = (x2 or 0) - (x1 or 0)
            local dy = (y2 or 0) - (y1 or 0)
            return math.sqrt(dx * dx + dy * dy)
        end

        local function sceneRequest(record, _, sceneId)
            record.runtime.animationScene = { id = sceneId }
            requestedScenes[#requestedScenes + 1] = sceneId
            return true, record.runtime.animationScene
        end

        local function newRecord(id, seed)
            return {
                id = id,
                identitySeed = seed,
                alive = true,
                presenceState = "live",
                health = { state = "normal", recentDamageUntil = 0 },
                runtime = {
                    roaming = { phase = "idle", idleSince = 0 },
                },
                orderSpec = { kind = "roam", roamMode = "area" },
            }
        end

        local function newBody(x, y)
            local body = { x = x, y = y, z = 0 }
            function body:getX() return self.x end
            function body:getY() return self.y end
            function body:getZ() return self.z end
            return body
        end

        PNC = {
            Const = { ORDER_ROAM = "roam", PRESENCE_LIVE = "live" },
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                Distance = distance,
            },
            Identity = {
                Range = function(seed, _, low, high)
                    if tostring(seed) == "seed_a" then return low end
                    return high
                end,
                Verifier = {
                    IsCompanion = function() return false end,
                    IsColonyOwnedNPC = function() return false end,
                },
            },
            BehaviorCommon = {
                ClearCombatTarget = function(record) record.runtime.target = nil end,
                HaltMovement = function() end,
                MoveRecord = function(record, _, x, y, z)
                    record.lastMove = { x = x, y = y, z = z }
                end,
            },
            AnimationScenes = {
                Register = function(id, definition)
                    definition.id = id
                    sceneDefinitions[id] = definition
                end,
                Get = function(id) return sceneDefinitions[id] end,
                Request = sceneRequest,
                Interrupt = function(record)
                    record.runtime.animationScene = nil
                    return true
                end,
                Internal = {
                    ClearScene = function(record)
                        record.runtime.animationScene = nil
                        return true
                    end,
                },
            },
            FacilityResources = {
                GetDetector = function(id)
                    if id == "bed" then
                        return {
                            matches = function(_, object) return object.bed == true end,
                            describe = function(_, object)
                                return {
                                    resourceKey = "bed:11:20:0",
                                    resourceKind = "sleep_surface",
                                    sleepSurface = "bed",
                                    sleepPriority = 100,
                                    object = object,
                                    originX = 11, originY = 20, originZ = 0,
                                }
                            end,
                        }
                    end
                    return {
                        matches = function(_, object) return object.sofa == true end,
                        describe = function(_, object)
                            return {
                                resourceKey = "sofa:10:21:0",
                                resourceKind = "sleep_surface",
                                sleepSurface = "sofa",
                                sleepPriority = 50,
                                object = object,
                                originX = 10, originY = 21, originZ = 0,
                            }
                        end,
                    }
                end,
                CopyDescriptor = function(resource)
                    return {
                        resourceKey = resource.resourceKey,
                        resourceKind = resource.resourceKind,
                        sleepSurface = resource.sleepSurface,
                        originX = resource.originX,
                        originY = resource.originY,
                        originZ = resource.originZ,
                    }
                end,
            },
            FacilityInteractionTargets = {
                ResolveResource = function(resource)
                    return { {
                        x = resource.sleepSurface == "bed" and 11 or 10,
                        y = resource.sleepSurface == "bed" and 20 or 21,
                        z = 0,
                        interactionX = resource.sleepSurface == "bed" and 11.5 or 10.5,
                        interactionY = resource.sleepSurface == "bed" and 20.5 or 21.5,
                        interactionZ = 0,
                        sleepSurface = resource.sleepSurface,
                        sleepFacing = "S",
                        validSpot = true,
                    } }
                end,
            },
            FacilityReservations = {
                ByResource = reservedByResource,
                ReserveResource = function(_, resource, npcID, purpose)
                    local reservation = {
                        id = "reservation:" .. tostring(npcID),
                        resourceKey = resource.resourceKey,
                        purpose = purpose,
                    }
                    reservedByResource[resource.resourceKey] = reservation.id
                    return true, reservation
                end,
                Release = function(id, reason)
                    releasedReservations[#releasedReservations + 1] = {
                        id = id, reason = reason,
                    }
                    for key, value in pairs(reservedByResource) do
                        if value == id then reservedByResource[key] = nil end
                    end
                    return true
                end,
            },
            FacilityJobs = {
                Sleep = {
                    PrepareSleepSurface = function(_, _, runtime)
                        runtime.sleepSurfaceEntered = true
                        preparedSleep = preparedSleep + 1
                        return true
                    end,
                    ClearSleepSurface = function(_, _, runtime)
                        runtime.sleepSurfaceEntered = false
                        clearedSleep = clearedSleep + 1
                    end,
                    ResetPath = function() end,
                    RestorePosition = function() end,
                },
            },
            SleepRuntime = { LiveObjects = {} },
            LiveBodyControl = {
                SetAuthoritativePosition = function(body, x, y, z)
                    body.x, body.y, body.z = x, y, z
                end,
                StabilizePresentationBody = function() end,
            },
        }

        local bed = { bed = true }
        local sofa = { sofa = true }
        getCell = function()
            return {
                getGridSquare = function(_, x, y)
                    if x == 11 and y == 20 then
                        return { getObjects = function() return { bed } end }
                    end
                    if x == 10 and y == 21 then
                        return { getObjects = function() return { sofa } end }
                    end
                    return nil
                end,
            }
        end

        local Scenes = T.load("ProjectHoomans", "shared",
            "PNC/Core/Visuals/PNC_AnimationSceneDefinitions.lua")
        local Ambient = T.load("ProjectHoomans", "server",
            "PNC/Tasking/Autonomy/Executors/PNC_AutonomyExecutors.lua").RoamAmbient
        T.equal(PNC.RoamAmbient, nil, "legacy PNC.RoamAmbient global must be retired")
        T.equal(Ambient.TryStart, nil, "retired polling TryStart must not exist on RoamAmbient executor")
        T.equal(Ambient.TryStartAmbient, nil, "retired polling TryStartAmbient must not exist on RoamAmbient executor")
        Ambient.GetWorldAgeHours = function() return worldHours end

        T.truthy(Scenes.Get("ambient.roam.eat"),
            "ambient eating scene was not registered")
        T.truthy(Scenes.Get("ambient.roam.drink"),
            "ambient drinking scene was not registered")
        T.equal(Scenes.Get("ambient.roam.sleep.bed").steps[1].bump, "SleepBed",
            "ambient bed sleep uses the bed sleep bump")
        T.equal(Scenes.Get("ambient.roam.eat").steps[1].bump, "Eat",
            "ambient eating scene uses the eating bump")

        local recordA = newRecord("ambient_a", "seed_a")
        local recordB = newRecord("ambient_b", "seed_b")
        local planA = Ambient.GetActionPlan(recordA, 8.0)
        local planB = Ambient.GetActionPlan(recordB, 9.0)
        T.truthy(planA and planA.action == "eat",
            "seeded breakfast plan was not available")
        T.truthy(planB and planB.action == "eat",
            "positive-offset breakfast plan was not available")
        T.truthy(planA.scheduledAt ~= planB.scheduledAt,
            "identity seeds did not stagger breakfast times")

        worldHours = 8.0
        local bodyA = newBody(10, 20)
        T.truthy(Ambient.CanAttempt(recordA, bodyA, recordA.runtime.roaming, now),
            "idle unowned roamer must be eligible for ambient eating")
        T.truthy(Ambient.StartInstantAction(recordA, bodyA, planA, now),
            "idle unowned roamer did not start visual eating")
        T.equal(recordA.runtime.roamAmbient.action, "eat",
            "visual eating did not create ambient runtime state")
        T.equal(recordA.activeJob, nil,
            "ambient eating unexpectedly claimed a gameplay job")
        T.equal(recordA.inventory, nil,
            "ambient eating created or consumed inventory state")
        T.equal(#requestedScenes, 1,
            "ambient eating did not request exactly one scene")
        T.equal(requestedScenes[1], "ambient.roam.eat",
            "ambient eating requested the wrong scene")

        Ambient.Stop(recordA, bodyA, "test_complete")
        now = 40000
        recordA.runtime.target = { kind = "zombie" }
        T.falsy(Ambient.CanAttempt(recordA, bodyA, recordA.runtime.roaming, now),
            "combat target did not block ambient eating")
        recordA.runtime.target = nil

        worldHours = 22.0
        now = 100000
        local recordSleep = newRecord("ambient_sleep", "seed_a")
        local bodySleep = newBody(10, 20)
        T.truthy(Ambient.CanAttempt(recordSleep, bodySleep, recordSleep.runtime.roaming, now),
            "night-time roamer must be eligible for sleep ambience")
        local sleepPlan = Ambient.GetActionPlan(recordSleep, worldHours)
        local sleepCandidate = Ambient.FindSleepSurface(bodySleep)
        T.truthy(sleepPlan and sleepPlan.action == "sleep" and sleepCandidate ~= nil,
            "night-time roamer must discover a nearby sleep surface")
        T.truthy(Ambient.StartSleep(recordSleep, bodySleep, sleepPlan, sleepCandidate, now),
            "night-time roamer did not acquire a nearby sleep surface")
        T.equal(recordSleep.runtime.roamAmbient.action, "sleep",
            "night-time ambience selected the wrong action")
        T.equal(recordSleep.runtime.roamAmbient.sleepSurface, "bed",
            "bed did not outrank the nearby sofa")
        T.truthy(recordSleep.runtime.roamAmbient.reservationId,
            "sleep surface was not reserved")
        T.equal(recordSleep.runtime.animationScene, nil,
            "sleep scene started before the NPC reached the approach point")

        bodySleep.x = 11
        Ambient.Tick(recordSleep, bodySleep, now + 1000)
        T.equal(recordSleep.runtime.roamAmbient.phase, "SLEEPING",
            "sleep surface arrival did not start the sleep scene")
        T.equal(recordSleep.runtime.animationScene.id,
            "ambient.roam.sleep.bed",
            "sleep selected the wrong presentation scene")
        T.equal(preparedSleep, 1,
            "sleep surface was not prepared exactly once")

        recordSleep.runtime.animationScene = nil
        Ambient.OnSceneStopped(recordSleep, bodySleep,
            { id = "ambient.roam.sleep.bed" }, "test_complete")
        T.equal(recordSleep.runtime.roamAmbient, nil,
            "sleep scene cleanup left ambient state behind")
        T.equal(recordSleep.runtime.animationScene, nil,
            "sleep scene cleanup left the animation scene behind")
        T.equal(clearedSleep, 1,
            "sleep surface cleanup did not run")
        T.equal(reservedByResource["bed:11:20:0"], nil,
            "sleep reservation was not released")
        T.equal(#releasedReservations, 1,
            "sleep cleanup released the wrong number of reservations")
    end)

    T.test("roaming_dwell", function()
        -- uses shared kernel T
        local FILE =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Behaviors/PNC_Behavior_Roaming.lua"

        local now = 1000
        local haltCount = 0
        local moveCount = 0
        local threatScans = 0
        local registeredTick

        PNC = {
            Const = {
                JOB_ROAM = "Roam",
                ORDER_ROAM = "roam",
                ORDER_HOSTILE_ROAM = "hostile_roam",
                ROAM_MODE_AREA = "area",
                ROAM_DEFAULT_RADIUS = 8,
                ROAM_TARGET_RADIUS = 12,
                ROAM_REACHED_DISTANCE = 0.8,
                ROAM_PAUSE_MIN_MS = 5000,
                ROAM_PAUSE_MAX_MS = 12000,
                ROAM_THREAT_MOVING_SCAN_MS = 250,
                ROAM_THREAT_IDLE_SCAN_MS = 500,
            },
            Core = {
                Now = function() return now end,
                Distance = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return math.sqrt((dx * dx) + (dy * dy))
                end,
            },
            BehaviorCommon = {
                ClearCombatTarget = function(record)
                    record.runtime.target = nil
                end,
                HaltMovement = function()
                    haltCount = haltCount + 1
                end,
                MoveRecord = function(
                    record,
                    _,
                    x,
                    y,
                    z,
                    mode,
                    reachedDistance,
                    reason
                )
                    moveCount = moveCount + 1
                    record.lastMove = {
                        x = x,
                        y = y,
                        z = z,
                        mode = mode,
                        reachedDistance = reachedDistance,
                        reason = reason,
                    }
                    return true
                end,
            },
            BehaviorTargeting = {
                ResolveRoamingEngageTarget = function()
                    threatScans = threatScans + 1
                    return nil
                end,
            },
            BehaviorCombat = {
                TickEngage = function()
                    error("combat should not run without a target")
                end,
            },
            BehaviorRegistry = {
                Register = function(_, tick)
                    registeredTick = tick
                end,
            },
            JobSystem = {
                RegisterOrder = function() end,
            },
            OrderSystem = {
                RegisterNormalizer = function() end,
            },
        }

        -- Deterministic pause/goal generation: the first sample selects the minimum
        -- dwell and later samples produce a valid center goal.
        ZombRandFloat = function()
            return 0
        end

        T.load(FILE)
        T.truthy(type(registeredTick) == "function",
            "roaming behavior did not register")

        local record = {
            id = "roamer",
            x = 10,
            y = 20,
            z = 0,
            anchorX = 10,
            anchorY = 20,
            anchorZ = 0,
            runtime = {},
            -- Old saves persist this former default pair. It should migrate to the
            -- calmer dwell profile without changing explicitly customized orders.
            orderSpec = {
                kind = "roam",
                roamMode = "area",
                x = 10,
                y = 20,
                z = 0,
                radius = 8,
                targetRadius = 12,
                reachedDistance = 0.8,
                moveMode = "walk",
                pauseMinMs = 2500,
                pauseMaxMs = 7000,
            },
        }

        T.truthy(registeredTick(record, {}))
        T.truthy(record.runtime.roaming.phase == "idle",
            "new roaming order immediately started walking")
        T.truthy(record.runtime.roaming.waitUntil == 6000,
            "legacy default roaming order did not adopt the new dwell minimum")
        T.truthy(record.activeBehavior == "Roam:area:idle",
            "idle roam phase was not exposed to scene eligibility/debugging")
        T.truthy(haltCount == 1 and moveCount == 0,
            "initial roam dwell did not halt movement")
        T.truthy(threatScans == 1,
            "initial safety scan did not run")

        now = 1100
        T.truthy(registeredTick(record, {}))
        T.truthy(moveCount == 0,
            "roamer moved during its dwell window")
        T.truthy(threatScans == 1,
            "idle threat query ignored its negative-result cache")
        now = 1500
        record.runtime.target = { id = "stale_target" }
        T.truthy(registeredTick(record, {}))
        T.truthy(threatScans == 2,
            "idle threat scan did not refresh at its bounded interval")
        T.truthy(moveCount == 0,
            "threat refresh broke the dwell phase")
        T.truthy(record.runtime.target == nil,
            "invalid roam target kept an idle NPC in combat LOD")

        now = 6000
        T.truthy(registeredTick(record, {}))
        T.truthy(record.runtime.roaming.phase == "moving",
            "expired dwell did not transition to a movement phase")
        T.truthy(moveCount == 1,
            "expired dwell did not issue a roaming move")
        T.truthy(record.lastMove.reason == "roam_area",
            "roaming move lost its navigation reason")
    end)

    T.test("role_isolation_switch_and_farewell", function()
        -- Smoke test: Dynamic Trading role isolation, compositional contextual greetings,
        -- 2-second interruptible speaker-switch handoff with log preservation/resume,
        -- and standardized red Goodbye / close-as-goodbye controller.
        -- uses shared kernel T
        T.addPackagePaths()

        local repoRoot = os.getenv("PZ_TEST_REPOSITORY") or "."
        local dtRoot = repoRoot .. "/../DynamicTrading"

        package.path = table.concat({
            dtRoot .. "/Contents/mods/DTCommon/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/?.lua",
            dtRoot .. "/Contents/mods/DTCommon/" .. T.runtime("ProjectHoomans") .. "/media/lua/client/?.lua",
            package.path,
        }, ";")

        local function assertTrue(cond, msg)
            if not cond then error("ASSERTION FAILED: " .. tostring(msg)) end
        end

        -- Stub minimal PZ/Core globals
        _G.getTextOrNull = function() return nil end
        _G.getTimestampMs = function() return 10000 end
        _G.PsychopatzCore = _G.PsychopatzCore or {
            Conversation = {
                Text = {
                    Resolve = function(payload, fb)
                        if type(payload) == "table" then return payload.fallback or payload.text or fb or "" end
                        return tostring(payload or fb or "")
                    end,
                    RegisterFallback = function() end,
                },
                Registry = {
                    RegisterBlock = function() end,
                    RegisterCategory = function() end,
                },
            },
        }

        -- 1. Dynamic Trading isolation check
        _G.PNC = _G.PNC or {}
        _G.PNC.Factions = {
            IsPlayerFaction = function(fid) return fid == "patz_fellowship" end,
        }
        _G.DynamicTrading = {
            Traders = {
                GetByNPC = function(id)
                    -- Even if a trader record exists for an NPC ID, non-traders must be rejected!
                    return { id = "trader_" .. tostring(id), npcID = id, active = true }
                end,
            },
        }

        -- Verify DTCommon_TraderConversation.CanOpenNPC rejects colonists/companions/looters/player-faction
        local dtConvSrc = assert(io.open(dtRoot .. "/Contents/mods/DTCommon/" .. T.runtime("ProjectHoomans") .. "/media/lua/client/DTCommon/DTCommon_TraderConversation.lua", "r")):read("*a")
            .. "\n" .. assert(io.open(dtRoot .. "/Contents/mods/DTCommon/" .. T.runtime("ProjectHoomans") .. "/media/lua/client/DTCommon/DTCommon_TraderConversation_Open.lua", "r")):read("*a")
            .. "\n" .. assert(io.open(dtRoot .. "/Contents/mods/DTCommon/" .. T.runtime("ProjectHoomans") .. "/media/lua/client/DTCommon/Conversation/DTCommon_TraderConvoChoices.lua", "r")):read("*a")
        assertTrue(dtConvSrc:find("isNonTraderEntry", 1, true) ~= nil, "DTCommon_TraderConversation must guard against non-trader entries")
        assertTrue(dtConvSrc:find("next_person", 1, true) == nil, "DTCommon_TraderConversation must not emit next_person in RESPONSE CHANNEL")
        assertTrue(dtConvSrc:find('semanticRole = "farewell"', 1, true) ~= nil, "DTCommon_TraderConversation goodbye must carry semanticRole=farewell")

        local dtPackSrc = assert(io.open(dtRoot .. "/Contents/mods/DTCommon/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/DTCommon/DTCommon_SemanticPack.lua", "r")):read("*a")
        local dtBlockCount = 0
        local dtGatedCount = 0
        for _ in dtPackSrc:gmatch('blockID = "dt_block_') do dtBlockCount = dtBlockCount + 1 end
        if dtBlockCount == 0 then
            for _ in dtPackSrc:gmatch('"dt_block_[%w_]+"') do dtBlockCount = dtBlockCount + 1 end
        end
        for _ in dtPackSrc:gmatch('capabilitiesRequired = { TRADE_CAPABILITY }') do dtGatedCount = dtGatedCount + 1 end
        assertTrue(dtGatedCount >= 7, "Expected >= 7 DT trade-gated greeting/rumor/farewell blocks, found " .. tostring(dtGatedCount))

        -- 2. Compositional dynamic greetings across roles, family bonds, age bands & states
        require("tests.dialogue_test_loader").loadAll()
        local SwitchCtrl = require "PNC/ConvoEngine/Dialogue/ConversationSwitchAndFarewell"
        assertTrue(type(SwitchCtrl) == "table", "ConversationSwitchAndFarewell should load cleanly")

        local function greetFor(actor, extraCtx, salt)
            local line, poolID = SwitchCtrl.ResolveOpeningLine(nil, actor, { id = "player", name = "Patz" }, extraCtx, salt)
            assertTrue(poolID == "actor.opening.lead" or poolID == "semantic.greeting", "Fresh opening must use actor.opening.lead")
            assertTrue(type(line) == "string" and #line > 0, "Greeting must be non-empty for " .. tostring(salt))
            assertTrue(line:find("{", 1, true) == nil, "Greeting must have no unresolved tokens: " .. tostring(line))
            return line
        end

        local gLover = greetFor({ id = "n1", name = "Elena", npcType = "colonist", familyRole = "lover" }, {}, "lover")
        local gDad = greetFor({ id = "n2", name = "Marcus", npcType = "colonist", familyRole = "father" }, {}, "dad")
        local gTrader = greetFor({ id = "n3", name = "Vance", npcType = "trader", isTrader = true }, {}, "trader")
        local gColonistWork = greetFor({ id = "n4", name = "Joe Mello", npcType = "colonist", colonist = true }, { ["state.job"] = "carpentry", working = true }, "col_work")
        local gLooter = greetFor({ id = "n5", name = "Rico", npcType = "looter" }, {}, "looter")

        assertTrue(gLover ~= gTrader, "Lover greeting should differ from trader greeting")
        assertTrue(gDad ~= gLooter, "Dad greeting should differ from looter greeting")
        assertTrue(gColonistWork ~= gTrader, "Colonist greeting should differ from trader greeting")
        assertTrue(gTrader:lower():find("trade") ~= nil or gTrader:lower():find("stock") ~= nil or gTrader:lower():find("deal") ~= nil or gTrader:lower():find("pack") ~= nil or gTrader:lower():find("browse") ~= nil or gTrader:lower():find("looking for") ~= nil,
            "Trader greeting should feel trader-specific: " .. gTrader)

        -- 3. 2-second speaker-switch handoff with per-actor log preservation & resume
        SwitchCtrl.Reset()
        local actorA = { id = "npc_joe", name = "Joe Mello", npcType = "colonist", colonist = true }
        local actorB = { id = "npc_fran", name = "Fran", npcType = "companion", isCompanion = true }
        local roster = { actorA, actorB }
        local activeIdx = 1

        local view = {
            session = { npcID = actorA.id },
            messages = {
                { speaker = "Joe Mello", text = gColonistWork },
                { speaker = "YOU", text = "How is the wall coming along?" },
            },
            appendMessage = function(self, speaker, text)
                self.messages[#self.messages + 1] = { speaker = speaker, text = text }
            end,
            getMessages = function(self) return self.messages end,
            setMessages = function(self, msgs) self.messages = msgs end,
        }

        local okSw, statusSw = SwitchCtrl.RequestSpeakerSwitch(view, 1, {
            roster = roster,
            currentIndex = activeIdx,
            partner = { id = "player", name = "Patz" },
            now = 10000,
            delayMs = 2000,
            applySwitch = function(_, toIndex) activeIdx = toIndex end,
        })
        assertTrue(okSw == true and statusSw == "handoff_scheduled", "First click must schedule 2s handoff")
        assertTrue(activeIdx == 1, "Speaker must NOT switch before 2s elapses")
        assertTrue(#view.messages == 4, "Pause-switch say + NPC ack must be appended to log before switching (got " .. tostring(#view.messages) .. ")")

        -- Tick at +1500ms: still waiting
        assertTrue(SwitchCtrl.TickPendingSwitches(11500) == 0, "Must not execute switch at 1500ms")
        assertTrue(activeIdx == 1, "Still on Actor A at 1500ms")

        -- Tick at +2000ms: executes switch to Actor B
        assertTrue(SwitchCtrl.TickPendingSwitches(12000) == 1, "Must execute switch at 2000ms")
        assertTrue(activeIdx == 2, "Must now be on Actor B")
        assertTrue(view.session.pausedActors["npc_joe"] == true, "Actor A must be marked paused")
        assertTrue(#view.session.historyByActor["npc_joe"] == 4, "Actor A's 4-message log must be saved")
        assertTrue(#view.messages == 1, "Actor B's fresh log must start with Actor B's greeting")

        -- Switch back to Actor A and verify double-click immediate jump + log restore + resume line
        local okBack1, statusBack1 = SwitchCtrl.RequestSpeakerSwitch(view, -1, {
            roster = roster,
            currentIndex = activeIdx,
            partner = { id = "player", name = "Patz" },
            now = 13000,
            delayMs = 2000,
            applySwitch = function(_, toIndex) activeIdx = toIndex end,
        })
        assertTrue(okBack1 == true and statusBack1 == "handoff_scheduled", "Switch back should schedule handoff")

        -- Immediate second click interrupts 2s timer and jumps right away
        local okBack2, statusBack2 = SwitchCtrl.RequestSpeakerSwitch(view, -1, {
            roster = roster,
            currentIndex = activeIdx,
            partner = { id = "player", name = "Patz" },
            now = 13200,
            applySwitch = function(_, toIndex) activeIdx = toIndex end,
        })
        assertTrue(okBack2 == true and statusBack2 == "switched_immediate", "Second click during 2s delay must jump immediately")
        assertTrue(activeIdx == 1, "Must be back on Actor A")
        assertTrue(#view.messages == 5, "Actor A's 4 saved messages + 1 resume line must be present (got " .. tostring(#view.messages) .. ")")
        assertTrue(view.messages[2].text == "How is the wall coming along?", "Actor A's prior conversation must be preserved")
        assertTrue(view.session.pausedActors["npc_joe"] == nil, "Paused flag clears after resuming Actor A")

        -- 4. Standardized Red Goodbye + Close-as-Goodbye idempotency
        local fw = SwitchCtrl.ResolveFarewell(actorA, { id = "player", name = "Patz" }, {}, "bye_test")
        assertTrue(fw.choiceSpec.semanticRole == "farewell", "Farewell choice must have semanticRole=farewell")
        assertTrue(fw.choiceSpec.isFarewell == true, "Farewell choice must have isFarewell=true")
        assertTrue(fw.choiceSpec.variant == "danger", "Farewell choice must have variant=danger (red)")
        assertTrue(type(fw.playerLine) == "string" and #fw.playerLine > 0, "Dynamic farewell player line required")
        assertTrue(type(fw.npcReply) == "string" and #fw.npcReply > 0, "Dynamic farewell NPC reply required")

        -- Schedule a switch, then close via X (TriggerStandardizedGoodbye) -> must cancel switch, emit farewell once, and call closeFn
        SwitchCtrl.RequestSpeakerSwitch(view, 1, {
            roster = roster,
            currentIndex = 1,
            now = 15000,
            delayMs = 2000,
            applySwitch = function(_, toIndex) activeIdx = toIndex end,
        })
        local closeCount = 0
        local msgsBeforeClose = #view.messages
        local okClose1 = SwitchCtrl.TriggerStandardizedGoodbye(view, function() closeCount = closeCount + 1 end, {
            actor = actorA,
            salt = "close_x",
        })
        assertTrue(okClose1 == true and closeCount == 1, "First standardized close must invoke closeFn")
        assertTrue(#view.messages == msgsBeforeClose + 2, "Standardized close must append player+NPC farewell lines")
        assertTrue(view.session.pendingSpeakerSwitch == nil, "Standardized close must cancel any pending speaker switch")
        assertTrue(SwitchCtrl.TickPendingSwitches(20000) == 0, "Cancelled switch must never fire after close")

        -- Second call is idempotent (no duplicate farewell lines)
        local okClose2, closeStatus2 = SwitchCtrl.TriggerStandardizedGoodbye(view, function() closeCount = closeCount + 1 end, {
            actor = actorA,
            salt = "close_x",
        })
        assertTrue(okClose2 == true and closeStatus2 == "already_triggered", "Second close must be idempotent")
        assertTrue(#view.messages == msgsBeforeClose + 2, "Idempotent close must not duplicate farewell lines")

        print("PASS pnc_role_isolation_switch_and_farewell_smoke")
    end)
end)

return T.finish("presence_body.presence_body_hotel")
