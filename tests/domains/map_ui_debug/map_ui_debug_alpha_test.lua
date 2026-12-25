-- Consolidated ProjectHoomans domain test suite: map_ui_debug/map_ui_debug_alpha (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("map_ui_debug.map_ui_debug_alpha", function()
    T.test("audio_debug_model", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {
            Core = {},
            NPCVoice = {},
        }

        local function javaList(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
            }
        end

        Registries = {
            SOUND_KEY = {
                values = function()
                    return javaList({ "AcousticGuitarBreak" })
                end,
            },
        }

        GameSounds = {
            getCategories = function()
                return javaList({ "Debug" })
            end,
            getSoundsInCategory = function(category)
                T.equal(category, "Debug", "SFX category was not forwarded")
                return javaList({
                    {
                        getName = function() return "UI_Click" end,
                        getCategory = function() return "Debug" end,
                    },
                })
            end,
            isKnownSound = function(name) return name == "UI_Click" end,
            previewSound = function(name) T.equal(name, "UI_Click", "SFX name") end,
            stopPreview = function() end,
        }

        local Model = T.load("ProjectHoomans", "client",
            "PNC/UI/PNC_AudioDebugModel.lua")

        local voiceEvents = Model.GetVoiceEvents()
        T.truthy(#voiceEvents >= 40, "base voice event catalog is unexpectedly small")
        T.truthy(voiceEvents[1].suffix, "voice event suffix missing")

        local sfx = Model.GetSFXCatalog()
        T.equal(#sfx, 1, "SFX catalog did not enumerate sounds")
        T.equal(sfx[1].name, "UI_Click", "SFX name was not read")
        T.truthy(Model.PlaySFX("UI_Click"), "known SFX did not play")
    end)

    T.test("base_ui", function()
        -- uses shared kernel T
        local windowSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseWindow.lua")
        local buildingSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseBuildingTab.lua")
        local buildingViewSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseBuildingView.lua")
        local buildingCardsSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseBuildingCards.lua")
        local buildingDataSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseBuildingData.lua")
        local buildingCatalogSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseBuildingCatalog.lua")
        local queueSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseQueue.lua")
        local lifecycleSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseWindowLifecycle.lua")
        local inventoryListSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Inventory/PNC_InventoryUI_List.lua")
        local inventoryListInputSource = T.read("PsychopatzCore", "client",
            "PsychopatzCore/UI/Inventory/List/_Input.lua")
        local facilityProviderSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Shared/PNC_FacilityBuildProvider.lua")
        local facilityCardSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Shared/PNC_FacilityBuildCard.lua")
        local hubSource = T.read("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub.lua")
        local hubWindowSource = T.read("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_Window.lua")
        local registrySource = T.read("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_Registry.lua")
        local registryActionsSource = T.read("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_Registry_Actions.lua")
        local registryCategoriesSource = T.read("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_Registry_Categories.lua")
        local baseTabSource = T.read("ProjectHoomans", "client",
            "PNC/UI/SettlementManagement/PNC_SettlementManagement_Tab.lua")
        local territorySource = T.read("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_BaseTerritoryActions.lua")
        local outcomesSource = T.read("ProjectHoomans", "client",
            "PNC/Conversation/Blocks/ConversationComposer/PNC_ConversationComposer_Outcomes.lua")
            .. "\n" .. T.read("ProjectHoomans", "client",
                "PNC/Conversation/Blocks/ConversationComposer/PNC_ConversationComposer_Outcomes_Receive.lua")
            .. "\n" .. T.read("ProjectHoomans", "client",
                "PNC/Conversation/Blocks/ConversationComposer/PNC_ConversationComposer_Outcomes_Receive_Presentation.lua")
        local colonyRequestsSource = T.read("ProjectHoomans", "client",
            "PNC/Networking/ClientRequests/PNC_ClientRequests_ColonyActions.lua")

        T.contains(windowSource, 'id = "pnc-command-hub-base-widget"',
            "Base window is not installed as a detachable widget")
        T.contains(windowSource, 'persistenceKey = "PNC.CommandHub.Base"',
            "Base window does not persist its geometry")
        T.contains(windowSource, "focusObjectInfoName",
            "Base handoff does not accept native object identity")
        T.contains(windowSource, "focus_resolved",
            "Base handoff does not report whether focus succeeded")
        T.contains(windowSource, "facility_focus_not_found",
            "Base handoff silently accepts an unresolved facility")
        T.contains(windowSource, '{ "base", tr',
            "Base tab is missing")
        T.contains(windowSource, '{ "facilities", tr',
            "Facilities tab is missing")
        T.contains(windowSource, '{ "buildings", tr',
            "Buildings tab is missing")
        T.contains(windowSource, "local tabOrder = { \"base\", \"facilities\", \"buildings\" }",
            "Base tab layout does not use an explicit tab count")
        T.contains(lifecycleSource, "BaseTab.Rebuild",
            "Base window does not refresh the authoritative facility tab")
        T.contains(lifecycleSource, "BuildingTab.Rebuild",
            "Base window does not refresh the building catalog tab")
        T.contains(buildingCardsSource, "BuildUI.FacilityCard",
            "Building tab does not reuse the established facility card surface")
        T.contains(buildingViewSource, "Data.CatalogOptions",
            "Base catalogs are not separated into facilities and buildings")
        T.contains(buildingViewSource, "FacilityBuildTarget.MatchesOption",
            "Base facility focus does not use canonical native identity")
        T.contains(buildingDataSource, 'option.id ~= "stockpile"',
            "Stockpile is still exposed in the Facilities catalog")
        T.contains(buildingCatalogSource, "FilterFacilityRecipes",
            "Buildings catalog does not remove facility-backed recipes")
        T.contains(buildingCatalogSource, "SetRowsStable",
            "Buildings catalog still clears live lists during refresh")
        T.contains(inventoryListInputSource, "function ISPsychopatzInventoryList:resolveMouse",
            "Building catalog list does not normalize resized/scrolling input coordinates")
        T.contains(buildingCatalogSource, "buildRecipePreview",
            "Buildings catalog is missing the selected-recipe preview pane")
        T.contains(facilityCardSource, "BuildUI.DrawNativePreview",
            "Native building preview compositor is not shared with the Buildings tab")
        T.contains(buildingViewSource, "PNC/UI/Shared/PNC_FacilityBuildProvider",
            "Buildings tab still depends on the removed facility modal")
        T.contains(facilityProviderSource, "PNC_FacilityBuildTarget",
            "Facility provider does not expose the canonical build target resolver")
        T.contains(buildingViewSource, "REQUIREMENTS",
            "Building tab does not expose the lower material requirements pane")
        T.contains(buildingViewSource, "ISScrollingListBox.onMouseDown(list, x, y)",
            "Building queue click handler bypasses native scrolling-list selection")
        T.contains(buildingViewSource, "baseBuildingCloseButton",
            "Building tab is missing the reference-style cancel action")
        T.contains(buildingViewSource, "baseBuildingCards or {}",
            "Facility cards are not hidden when the Buildings catalog is active")
        T.contains(lifecycleSource, "requestResponsiveLayout(false)",
            "Base snapshot refresh still forces a full layout and can blink lists")
        T.contains(buildingSource, "RequestDebugFacilityMaterials",
            "Building debug material action was not preserved")
        T.contains(buildingSource, "building_debug_get_items",
            "Legacy building debug action fallback was not preserved")
        T.contains(queueSource, "facility.activeTask",
            "Base queue does not project facility work")
        T.contains(queueSource, "work_cancel",
            "Base queue does not preserve cancellation protocol")
        T.contains(queueSource, "resume_work",
            "Base queue does not preserve the resume action route")
        T.contains(hubSource, "PNC/UI/Base/PNC_BaseWindow",
            "Command Hub does not load the Base widget")
        T.contains(hubWindowSource, "function Hub.OpenBase",
            "Command Hub does not expose the Base branch opener")
        T.contains(hubWindowSource, "function Hub.OpenTerritorySetup",
            "Command Hub does not expose the conversation territory setup opener")
        T.contains(hubWindowSource, "requestColonySnapshot()",
            "Command Hub does not bootstrap its colony snapshot")
        T.contains(registryCategoriesSource, "UI_PNC_CommandHub_Category_Base",
            "Command Hub category is not named Base")
        T.contains(registryCategoriesSource, "enabled = Gates.HasColony",
            "Base category is still gated behind stockpile completion")
        T.contains(registryActionsSource, "PNC.BaseUI",
            "Command Hub does not use the Base widget")
        T.contains(territorySource, "local latest = snapshotFor(window)",
            "Base territory requests still capture stale multiplayer state")
        T.contains(outcomesSource, "PNC.CommandHub.OpenTerritorySetup",
            "Conversation territory outcome does not target the Base Zone selector")
        T.contains(colonyRequestsSource, 'return true, "sent", args.requestId',
            "Colony actions do not expose their async request id to Base")
        T.falsy(baseTabSource:find('"claim"', 1, true),
            "Base tab still exposes a duplicate territory claim control")
        T.falsy(baseTabSource:find('"expand"', 1, true),
            "Base tab still exposes a duplicate territory expand control")
        T.falsy(baseTabSource:find('"shrink"', 1, true),
            "Base tab still exposes a duplicate territory shrink control")
        T.contains(baseTabSource, "task and task.id ~= nil",
            "Base tab does not recognize active construction tasks")
        T.contains(queueSource, "Components.SetRowsStable",
            "Base construction queue still clears its native list on refresh")
        T.falsy(baseTabSource:find('"build_facility"', 1, true),
            "Base tab still offers the retired BUILD A BUILDING modal")
        local buildingLayoutSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseBuildingLayout.lua")
        local buildingLayoutControlsSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseBuildingLayout_Controls.lua")
        local buildingLayoutPanesSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseBuildingLayout_Panes.lua")
        T.contains(buildingLayoutPanesSource, "window:layoutPane(",
            "Facilities lists are not offset below their section headings")
        T.contains(buildingLayoutControlsSource, "minimumCards",
            "Facilities bands are still clamped by independent floors")
        T.contains(buildingLayoutPanesSource, "maxCardWidth",
            "A single facility card still stretches across the whole window")
        T.falsy(buildingCardsSource:find("option.skillText", 1, true),
            "Details strip still repeats the card name/status/skill")
        T.contains(facilityCardSource, "setStencilRect",
            "Facility card text is not clipped to the card rect")
        -- The placement cursor is window-level state. The Buildings catalog runs its
        -- Apply with active=false on every snapshot refresh while the FACILITIES tab is
        -- visible, so cancelling from its Apply killed every facility placement one
        -- refresh after BUILD. The catalog keeps only the explicit cancel button path.
        T.falsy(buildingCatalogSource:find("catalog_inactive", 1, true),
            "Buildings catalog still cancels the placement during Apply")
        T.contains(buildingSource, 'Placement.Cancel(window, "tab_inactive")',
            "leaving both build tabs no longer cancels a live placement")

        package.preload["PNC/UI/Inventory/PNC_InventoryUI_Model"] = function()
            return { Probe = function() return {} end }
        end
        PNC = {
            FacilityDefinitions = {
                Get = function(id)
                    return id == "room_from_definition"
                        and { directWorkstation = false } or nil
                end,
            },
        }
        local CatalogData = T.load("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseBuildingData.lua")
        local facilities = CatalogData.CatalogOptions({
            { id = "bedroom", directWorkstation = false },
            { id = "stockpile", directWorkstation = false },
            { id = "room_from_definition" },
            { id = "forge", directWorkstation = true },
        }, "facilities")
        local buildings = CatalogData.CatalogOptions({
            { id = "bedroom", directWorkstation = false },
            { id = "stockpile", directWorkstation = false },
            { id = "room_from_definition" },
            { id = "forge", directWorkstation = true },
        }, "buildings")
        T.equal(#facilities, 3,
            "Facilities catalog did not retain rooms and workstations while hiding stockpile")
        T.equal(#buildings, 0,
            "Buildings catalog still uses the legacy facility-card provider")
    end)

    T.test("bootstrap_build_refund", function()
        -- A player-funded (bootstrap) build removes materials from the survivor's own
        -- inventory before the work order exists. If the queue rejects the order the
        -- materials must come back; otherwise a failed build silently costs items.
        -- uses shared kernel T
        T.addPackagePaths()

        local consumeCalls = {}
        local rollbackCalls = {}
        local queueResult = { nil, "UNKNOWN_OPERATION" }
        local queueSpecs = {}
        local facility = { id = "facility:1" }

        PNC = {
            ConstructionService = { Internal = {} },
            FacilityCostService = {
                ConsumePlayer = function(player, definition, options)
                    consumeCalls[#consumeCalls + 1] = {
                        player = player, definition = definition, options = options,
                    }
                    return true, { affordable = true, receipts = { { id = "r1" } },
                        reason = "consumed" }
                end,
                Rollback = function(quote)
                    rollbackCalls[#rollbackCalls + 1] = quote
                    return true
                end,
            },
            WorkService = {
                Commands = {
                    Queue = function(spec)
                        queueSpecs[#queueSpecs + 1] = spec
                        return queueResult[1], queueResult[2]
                    end,
                },
            },
            FacilityService = { RefreshState = function() end },
        }

        local definition = { id = "stockpile", bootstrapFromPlayer = true,
            buildCosts = { { fullType = "Base.Plank", amount = 4 } }, buildWork = 10 }
        local player = { getOnlineID = function() return 7 end,
            getUsername = function() return "survivor" end }
        local context = { colony = { id = "colony:1" }, faction = { id = "faction:1" },
            base = { id = "base:1" } }

        PNC.ConstructionService.Internal.ContextFor = function()
            return context
        end
        PNC.ConstructionService.Internal.RecipeRevisionFor = function() return 3 end

        local Service = T.load("ProjectHoomans", "server",
            "PNC/Production/ConstructionService/ConstructionService_Queueing/"
                .. "PNC_ConstructionService_Queueing_Build.lua")

        -- Rejected queue: materials are restored and the failure is reported.
        local order, reason = Service.QueueBuild(player, facility, definition)
        T.falsy(order ~= nil, "rejected bootstrap build returned an order")
        T.equal(reason, "UNKNOWN_OPERATION", "queue failure reason was not propagated")
        T.equal(#rollbackCalls, 1, "rejected bootstrap build did not refund materials")
        T.truthy(rollbackCalls[1] and rollbackCalls[1].receipts ~= nil,
            "refund ran without the consumption receipts")
        T.equal(facility.constructionState, nil,
            "rejected bootstrap build was marked under construction")
        T.equal(#consumeCalls, 1, "unexpected consumption count")
        T.truthy(consumeCalls[1].options and consumeCalls[1].options.keepReceipts == true,
            "bootstrap consumption discarded its rollback receipts")
        T.truthy(queueSpecs[1].payload.refund
            and queueSpecs[1].payload.refund.toPlayer == true,
            "bootstrap order did not record a player refund route")
        T.equal(queueSpecs[1].payload.refund.username, "survivor",
            "bootstrap order lost the paying survivor")
        T.equal(queueSpecs[1].payload.refund.onlineID, 7,
            "bootstrap order lost the paying survivor id")
        T.equal(queueSpecs[1].payload.requirements, nil,
            "bootstrap order pinned empty requirements instead of the real costs")

        -- Accepted queue: no refund, facility moves to construction.
        queueResult = { { id = "order:1" }, nil }
        order, reason = Service.QueueBuild(player, facility, definition)
        T.truthy(order ~= nil, "accepted bootstrap build returned no order")
        T.equal(#rollbackCalls, 1, "accepted bootstrap build refunded materials")
        T.equal(facility.constructionState, "UNDER_CONSTRUCTION",
            "accepted bootstrap build was not marked under construction")
        T.equal(facility.constructionWorkOrderId, "order:1",
            "accepted bootstrap build lost its work order id")

        local refunds = T.read("ProjectHoomans", "server",
            "PNC/Production/ConstructionService/ConstructionService_Lifecycle/"
                .. "PNC_ConstructionService_Lifecycle_Refunds.lua")
        T.contains(refunds, "Costs.RefundPlayer(player, refund.products)",
            "cancellation must return player-funded materials to the survivor")
    end)

    T.test("build_audit", function()
        -- The build pipeline audit is the trace surface used to diagnose a build that
        -- opens an overlay and then vanishes. It must register with the central debug
        -- settings, stay silent and allocation-free while disabled, and carry one
        -- correlation id plus millisecond stamps when enabled.
        -- uses shared kernel T
        T.addPackagePaths()

        local definitions = {}
        local lines = {}

        PNC = {
            Core = {
                LogInfo = function(message) lines[#lines + 1] = message end,
            },
        }
        PsychopatzCore = {
            DebugSettings = {
                Register = function(definition)
                    definitions[definition.id] = definition
                end,
                IsEnabled = function() return false end,
            },
        }

        local Diagnostics = T.load("ProjectHoomans", "shared",
            "PNC/Core/Diagnostics/PNC_PerformanceScalingDiagnostics.lua")
        local BuildAudit = T.load("ProjectHoomans", "shared",
            "PNC/Core/Diagnostics/PNC_BuildAudit.lua")

        local setting = definitions["ProjectHoomans.BuildAudit"]
        T.truthy(setting, "build audit setting was registered")
        T.falsy(setting.defaultEnabled, "build audit defaults off")
        T.truthy(setting.runtimeMutable, "build audit is runtime mutable")
        T.falsy(BuildAudit.Enabled(), "build audit starts disabled")
        T.falsy(BuildAudit.Log("placement_cancel", { "reason=test" }),
            "disabled build audit does not log")
        T.equal(#lines, 0, "disabled build audit writes nothing")

        setting.apply(true)
        T.truthy(BuildAudit.Enabled(), "build audit applies at runtime")
        T.truthy(BuildAudit.Log("placement_cancel", { "reason=placement_restart" }),
            "enabled build audit logs")
        T.equal(#lines, 1, "enabled build audit writes one line")
        T.contains(lines[1], "build_audit", "audit line carries the channel tag")
        T.contains(lines[1], "stage=placement_cancel", "audit line carries the stage")
        T.contains(lines[1], "reason=placement_restart",
            "audit line carries the reason")
        T.contains(lines[1], "t=", "audit line carries a millisecond stamp")

        -- Correlation between the click, the request and the verdict.
        local traceId = BuildAudit.TraceId()
        T.truthy(type(traceId) == "string" and traceId ~= "",
            "trace id is a non-empty string")
        T.truthy(BuildAudit.MarkSent(traceId), "request send time was recorded")
        T.truthy(BuildAudit.ElapsedMs(traceId) ~= nil,
            "elapsed time is available for a sent request")
        T.contains(BuildAudit.ElapsedField(traceId, "rtt_ms"), "rtt_ms=",
            "elapsed field is labelled")
        T.equal(BuildAudit.ElapsedField("build-unknown", "rtt_ms"), "rtt_ms=?",
            "unknown request reports an unknown elapsed time")

        local request = BuildAudit.RequestField(traceId)
        T.contains(request, "req=" .. traceId, "request field carries the trace id")

        -- The gate must survive a module that loads before the diagnostics channel.
        local savedChannel = PNC.PerformanceScalingDiagnostics
        PNC.PerformanceScalingDiagnostics = nil
        T.falsy(BuildAudit.Enabled(), "missing channel keeps the audit disabled")
        T.falsy(BuildAudit.Log("click", { "button=test" }),
            "missing channel does not log")
        T.equal(BuildAudit.NowMs(), 0,
            "missing channel falls back to a zero clock")
        PNC.PerformanceScalingDiagnostics = savedChannel
    end)

    T.test("build_recipe_catalog", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local function list(items)
            return {
                size = function() return #items end,
                get = function(_, index) return items[index + 1] end,
            }
        end

        local function copy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, item in pairs(value) do output[key] = copy(item) end
            return output
        end

        PNC = { Core = { DeepCopy = copy } }
        local input = {
            getPossibleInputItems = function()
                return list({ { getFullName = function() return "Base.Plank" end } })
            end,
            isItemCount = function() return true end,
            getIntAmount = function() return 2 end,
            isKeep = function() return false end,
            isTool = function() return false end,
        }
        local tool = {
            getPossibleInputItems = function()
                return list({ { getFullName = function() return "Base.Hammer" end } })
            end,
            isItemCount = function() return true end,
            getIntAmount = function() return 1 end,
            isKeep = function() return true end,
            isTool = function() return true end,
        }
        local craftRecipe = {
            getName = function() return "BuildTest" end,
            getTranslationName = function() return "Test Wall" end,
            getBuildCategory = function() return "Carpentry" end,
            getTime = function() return 120 end,
            getInputs = function() return list({ input, tool }) end,
            getRequiredSkillCount = function() return 0 end,
            getXPAwardCount = function() return 1 end,
            getXPAward = function()
                return {
                    getPerk = function()
                        return { getId = function() return "Woodwork" end }
                    end,
                    getAmount = function() return 4.5 end,
                }
            end,
        }
        local entityRecipe = {
            getCraftRecipe = function() return craftRecipe end,
        }
        local previewFace = {
            getWidth = function() return 2 end,
            getHeight = function() return 1 end,
            getzLayers = function() return 1 end,
            getMasterX = function() return 0 end,
            getMasterY = function() return 0 end,
            getMasterZ = function() return 0 end,
            getTileInfo = function(_, x)
                return { getSpriteName = function()
                    return x == 0 and "test_wall_a" or "test_wall_b"
                end }
            end,
        }
        local info = {
            getName = function() return "TestWall" end,
            getRecipe = function() return entityRecipe end,
            getFace = function(_, face) return face == "single" and previewFace or nil end,
            getMainSpriteNameUI = function() return "test_wall_icon" end,
            getIconTexture = function() return "native_test_texture" end,
        }
        SpriteConfigManager = {
            GetObjectInfoList = function() return list({ info }) end,
            GetObjectInfo = function(name)
                return name == "TestWall" and info or nil
            end,
        }

        local Catalog = T.load("ProjectHoomans", "shared",
            "PNC/Core/Production/PNC_BuildRecipeCatalog.lua")
        local rows = Catalog.Build()
        T.equal(#rows, 1, "entity recipe discovered")
        T.equal(rows[1].objectInfoName, "TestWall", "object identity persisted")
        T.equal(rows[1].materials, nil, "native objects stay out of public catalog")
        T.equal(rows[1].requirements[1].itemTypes[1], "Base.Plank",
            "stockpile input type discovered")
        T.equal(rows[1].requirements[1].amount, 2, "input amount discovered")
        T.falsy(rows[1].requirements[1].consumed == false,
            "consumed input remains consumable")
        T.equal(rows[1].requirements[2].consumed, false,
            "tool input is retained")
        T.equal(rows[1].xpAwards[1].skillId, "Woodwork",
            "recipe XP skill is discovered")
        T.equal(rows[1].xpAwards[1].amount, 4.5,
            "recipe XP amount is discovered")
        T.equal(Catalog.Get("TestWall").nativeObjectInfo, info,
            "runtime object resolves separately")
        T.equal(Catalog.Get("Base.TestWall").nativeObjectInfo, info,
            "full entity names resolve to short object-info names")
        T.equal(Catalog.Get("TestWall").iconTexture, "native_test_texture",
            "native UI texture stays available in the runtime descriptor")
        T.equal(#Catalog.Get("TestWall").previewTiles.tiles, 2,
            "multi-tile native preview geometry is retained at runtime")
        T.equal(rows[1].previewTiles, nil,
            "native preview objects stay out of the public catalog snapshot")
        T.equal(Catalog.Queries.FindForAliases({ "missing", "Test Wall" }),
            Catalog.Get("TestWall"), "display aliases resolve native descriptors")
        T.equal(Catalog.Queries.FindNativeObjectInfo("Base.TestWall"), info,
            "native object fallback resolves the full entity name")
    end)

    T.test("build_request_failure_feedback", function()
        -- A BUILD click that cannot open its selector or placement cursor must report
        -- failure. Previously BeginBuild returned true unconditionally, so the caller
        -- closed the window and the player was left with nothing.
        -- uses shared kernel T
        T.addPackagePaths()

        getSpecificPlayer = function()
            return { getZ = function() return 0 end }
        end

        package.preload[
            "PNC/UI/Shared/PNC_ColonyUIShared"
        ] = function()
            return { SettlementReason = function(reason) return reason end }
        end
        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            return { containsRegion = function() return true end }
        end

        local selectorResult = true
        local selectorReason
        local placementResult = true
        local placementReason
        local openedOptions

        package.preload[
            "PNC/UI/SettlementManagement/PNC_SettlementManagement_SelectorSupport"
        ] = function()
            return {
                Tr = function(_, fallback) return fallback end,
                EmptyRegion = function() return { levels = {} } end,
                BaseRegion = function() return { levels = {} } end,
                FacilityRegion = function() return { levels = {} } end,
                UsedGuideLayers = function() return {} end,
                ValidateConnected = function() return true end,
                OpenSelector = function(_, options)
                    openedOptions = options
                    if selectorResult == false then return false, selectorReason end
                    return true
                end,
                ApplyLocalResult = function() end,
            }
        end
        package.preload[
            "PNC/UI/Base/PNC_BaseBuildingPlacement"
        ] = function()
            return {
                Begin = function()
                    if placementResult == false then
                        return false, placementReason
                    end
                    return true
                end,
            }
        end

        local definitions = {
            legacy_hut = { buildCosts = { { fullType = "Base.Plank", amount = 2 } } },
            native_station = { directWorkstation = true,
                buildRecipeObjectInfoName = "Base.Log_Table",
                entityScript = "Base.Log_Table" },
        }

        PNC = {
            FacilityDefinitions = {
                Get = function(definitionId) return definitions[definitionId] end,
                GetLevel = function()
                    return { componentLimits = {
                        ["facility.footprint"] = { kind = "region", limit = 1 },
                    } }
                end,
            },
            BuildRecipeCatalog = {
                Get = function(name)
                    return { recipeKey = name, objectInfoName = name }
                end,
            },
            Client = {
                RequestCreateFacility = function() end,
            },
        }

        local Facility = require(
            "PNC/UI/SettlementManagement/"
            .. "PNC_SettlementManagement_FacilityActions")
        local window = { snapshot = { settlement = { id = "base:1", revision = 4 } } }

        local started, reason = Facility.BeginBuild(window, "legacy_hut")
        T.truthy(started == true, "open area selector did not start the build")
        T.truthy(openedOptions ~= nil, "area selector received no options")

        -- The selector refuses to open: the caller must be told, not left with a
        -- closed window and no build.
        selectorResult, selectorReason = false, "PLAYER_UNAVAILABLE"
        started, reason = Facility.BeginBuild(window, "legacy_hut")
        T.truthy(started == false, "failed selector still reported success")
        T.equal(reason, "PLAYER_UNAVAILABLE",
            "selector failure reason was not propagated")
        selectorResult, selectorReason = true, nil

        -- Native workstation placement cursor refuses to start.
        placementResult, placementReason = false, "BUILD_RECIPE_NOT_FOUND"
        started, reason = Facility.BeginBuild(window, "native_station")
        T.truthy(started == false, "failed placement still reported success")
        T.equal(reason, "BUILD_RECIPE_NOT_FOUND",
            "placement failure reason was not propagated")
        placementResult, placementReason = true, nil

        T.truthy(Facility.BeginBuild(window, "native_station") == true,
            "native workstation placement did not start")

        local source = T.read("ProjectHoomans", "client",
            "PNC/UI/SettlementManagement/"
                .. "PNC_SettlementManagement_FacilityActions.lua")
        T.contains(source, "if not selector then return false",
            "BeginBuild must fail when the selector does not open")
    end)

    T.test("character_window_data", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "client", "PNC/UI/CharacterWindow/")

        local itemData = {
            ["Base.Jacket"] = { name = "Leather Jacket", bite = 30, scratch = 50, insulation = 0.8, wind = 0.7, covered = { "Torso_Upper", "Torso_Lower" } },
            ["Base.Trousers"] = { name = "Trousers", bite = 10, scratch = 20, insulation = 0.4, wind = 0.3, covered = { "Groin", "UpperLeg_L", "UpperLeg_R" } },
        }

        PNC = {
            Equipment = {
                CreateItem = function(fullType)
                    local data = itemData[fullType]
                    if not data then return nil end
                    local condition = 10
                    local covered = {
                        size = function() return #data.covered end,
                        get = function(_, index) return data.covered[index + 1] end,
                    }
                    return {
                        getDisplayName = function() return data.name end,
                        getBiteDefense = function() return data.bite end,
                        getScratchDefense = function() return data.scratch end,
                        getInsulation = function() return data.insulation end,
                        getWindresist = function() return data.wind end,
                        getConditionMax = function() return 10 end,
                        getCondition = function() return condition end,
                        setCondition = function(_, value) condition = value end,
                        getWetness = function() return 0 end,
                        getHolesNumber = function() return 0 end,
                        getCoveredParts = function() return covered end,
                    }
                end,
            },
        }

        T.load(ROOT .. "PNC_CharacterWindow_Shared.lua")

        local snapshot = {
            id = "npc_ui",
            identitySeed = 42,
            presenceRevision = 7,
            isFemale = true,
            appearance = {
                hairModel = "Long",
                outfitItems = { "Base.Trousers" },
            },
            equipmentSummary = {
                primaryFullType = "Base.Axe",
                worn = {
                    Jacket = "Base.Jacket",
                    Pants = "Base.Trousers",
                },
            },
        }

        -- The Build 42 Kahlua environment used by the game may not expose the global
        -- next() function. Keep this nil while building rows so direct use regresses.
        local savedNext = next
        next = nil
        local rows = PNC.CharacterWindowShared.BuildClothingRows(snapshot, nil)
        next = savedNext
        T.equal(#rows, 2, "clothing row count")
        T.equal(rows[1].location, "Jacket", "stable clothing sort")
        T.equal(rows[1].name, "Leather Jacket", "display name")

        local summary = PNC.CharacterWindowShared.SummarizeClothing(rows)
        T.equal(summary.biteAverage, 20, "average bite defense")
        T.equal(summary.scratchAverage, 35, "average scratch defense")
        T.near(summary.insulationAverage, 0.6, 0.000001, "average insulation")
        T.near(summary.windAverage, 0.5, 0.000001, "average wind resistance")

        local payload = {
            snapshot = snapshot,
            equipment = {
                worn = {
                    Jacket = "Base.Trousers",
                    Pants = "Base.Jacket",
                },
            },
            inventory = {
                worn = { Jacket = "jacket_1", Pants = "pants_1" },
                items = {
                    jacket_1 = { id = "jacket_1", type = "Base.Jacket", cond = 4 },
                    pants_1 = { id = "pants_1", type = "Base.Trousers", cond = 10 },
                },
            },
        }
        local stateRows = PNC.CharacterWindowShared.BuildClothingRows(snapshot, payload, "npc_ui")
        T.equal(stateRows[1].condition, 4, "virtual clothing condition")
        T.near(stateRows[1].conditionRatio, 0.4, 0.000001, "virtual condition ratio")
        T.equal(stateRows[1].fullType, "Base.Jacket",
            "inventory worn map overrides stale equipment summary")
        local protection = PNC.CharacterWindowShared.BuildBodyProtection("npc_ui", snapshot, payload, stateRows)
        T.near(protection.Torso_Upper.bite, 12, 0.000001, "condition-adjusted covered bite defense")
        T.near(protection.Torso_Upper.scratch, 20, 0.000001, "condition-adjusted covered scratch defense")
        local insulation = PNC.CharacterWindowShared.BuildBodyInsulation("npc_ui", snapshot, payload, stateRows)
        T.near(insulation.Torso_Upper.insulation, 0.32, 0.000001, "condition-adjusted covered insulation")

        PNC.ClientPresenceSync = {
            BodyByID = {
                npc_ui = {
                    getBodyPartClothingDefense = function(_, index, bite)
                        return (bite and 20 or 10) + index
                    end,
                },
            },
        }
        protection = PNC.CharacterWindowShared.BuildBodyProtection("npc_ui", snapshot, nil, stateRows)
        T.equal(protection.Head.bite, 28, "live per-part bite defense")
        T.equal(protection.Head.scratch, 18, "live per-part scratch defense")

        local liveJacket = itemData["Base.Jacket"]
        local wornEntry = {
            getLocation = function() return "Jacket" end,
            getItem = function() return liveJacket end,
        }
        PNC.ClientPresenceSync.BodyByID.npc_ui = {
            getWornItems = function()
                return {
                    size = function() return 1 end,
                    get = function(_, index) return index == 0 and wornEntry or nil end,
                    getItem = function()
                        error("Build 42 getItem must not receive a legacy string location")
                    end,
                }
            end,
        }
        local liveRows = PNC.CharacterWindowShared.BuildClothingRows(snapshot, payload, "npc_ui")
        T.equal(liveRows[1].item, liveJacket, "Build 42 worn-item lookup uses typed-safe iteration")

        local spec = PNC.CharacterWindowShared.BuildPortraitSpec("npc_ui", snapshot, nil)
        T.equal(spec.id, "npc_ui", "portrait id")
        T.equal(spec.identitySeed, 42, "portrait seed")
        T.equal(spec.isFemale, true, "portrait gender")
        T.equal(spec.equipment.worn.Jacket, "Base.Jacket", "portrait equipment")

        local idleSignature = PNC.CharacterWindowShared.BuildActivitySignature(snapshot, nil)
        snapshot.treatmentState = {
            phase = "bandaging",
            partId = "Head",
            startedAt = 100,
            finishAt = 200,
        }
        local bandagingSignature = PNC.CharacterWindowShared.BuildActivitySignature(snapshot, nil)
        T.truthy(idleSignature ~= bandagingSignature,
            "medical activity changes the character refresh signature")
        local activity = PNC.CharacterWindowShared.GetMedicalActivity(snapshot, nil)
        T.equal(activity.label, "Self-bandaging", "self-treatment activity label")
        T.equal(activity.partId, "Head", "self-treatment activity body part")
        PNC.Network = { ClientState = { snapshots = {
            npc_ui = { id = "npc_ui", activeBehavior = "SelfBandage" },
        } } }
        T.equal(PNC.CharacterWindowShared.GetSnapshot(snapshot, { snapshot = snapshot }).activeBehavior,
            "SelfBandage", "character window uses the canonical live snapshot")
    end)

    T.test("character_window_interaction_title", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {
            UI = {
                Layout = {},
                Theme = {},
            },
        }
        PNC = {
            Conversation = {},
            Network = { ClientState = {} },
            CharacterWindowShared = {
                Text = function(_, fallback) return fallback end,
            },
        }

        local Tabs = T.load(
            "ProjectHoomans",
            "client",
            "PNC/UI/CharacterWindow/PNC_CharacterWindow_Interactions.lua"
        )

        T.equal(Tabs.FormatInteractionTitle({
            kind = "llm_social_reaction",
            interactionType = "player_insulted",
            choiceID = "insult",
        }), "PLAYER INSULTED", "LLM title uses the semantic interaction type")

        T.equal(Tabs.FormatInteractionTitle({
            kind = "llm_social_reaction",
            choiceID = "praise",
        }), "PLAYER PRAISED", "legacy LLM entry uses its reaction fallback")

        T.equal(Tabs.FormatInteractionTitle({
            kind = "npc_proximity_greeting",
        }), "NPC PROXIMITY GREETING", "non-LLM diary title remains unchanged")
    end)

    T.test("character_window_text", function()
        -- uses shared kernel T
        PNC = {}
        getText = function(key)
            if type(key) ~= "string" then
                error("getText received a non-string key")
            end
            return "translated:" .. key
        end

        local Shared = T.load(
            "ProjectHoomans", "client",
            "PNC/UI/CharacterWindow/PNC_CharacterWindow_Shared.lua")

        T.equal(Shared.Text(nil, "trait fallback"), "trait fallback",
            "missing translation key uses fallback without calling the engine")
        T.equal(Shared.Text("", "empty fallback"), "empty fallback",
            "empty translation key uses fallback")
        T.equal(Shared.Text("UI_Test_Trait", "fallback"),
            "translated:UI_Test_Trait",
            "valid translation key remains available")
    end)

    T.test("client_debug_spawn_initialization", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local player = {
            getUsername = function() return "DebugAdmin" end,
            getOnlineID = function() return 42 end,
            getX = function() return 10 end,
            getY = function() return 20 end,
            getZ = function() return 0 end,
        }
        local spawned
        local assigned
        local baseline
        local disclosure
        local knowledgeSnapshot
        local knowledgeSend
        local spawnCount = 0
        local baselineCount = 0

        PNC = {
            Const = {
                MODULE = "PNC",
                CMD_DEBUG = "DebugCommand",
                ORDER_FOLLOW = "follow",
                ORDER_HOSTILE_HUNT = "hostile_hunt",
                ORDER_ROAM = "roam",
                ROAM_MODE_AREA = "area",
                ROAM_DEFAULT_RADIUS = 12,
            },
            Core = {
                IsClientOnly = function() return false end,
                Now = function() return 500 end,
                LogInfo = function() end,
                LogWarn = function() end,
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local output = {}
                    for key, item in pairs(value) do
                        output[key] = PNC.Core.DeepCopy(item)
                    end
                    return output
                end,
            },
            Network = {
                ClientState = {},
                SendNPCKnowledge = function(receivedPlayer, snapshot, reason)
                    knowledgeSend = {
                        player = receivedPlayer,
                        snapshot = snapshot,
                        reason = reason,
                    }
                end,
            },
            Client = {
                CanUseDebug = function() return true end,
            },
            Registry = {},
            Inventory = {
                GetDebugEquipmentSpawnMode = function(_, requested)
                    return requested or "sandbox_chances"
                end,
            },
            ServerDebugCommandHandler = { Internal = {} },
            Recruitment = {
                Assign = function(receivedPlayer, record, options)
                    T.equal(receivedPlayer, player, "local debug spawn recruits for the player")
                    T.equal(options.source, "debug_companion_spawn")
                    assigned = record
                    return true
                end,
            },
            PlayerCharacters = {
                GetEntityKey = function(receivedPlayer, context)
                    T.equal(receivedPlayer, player,
                        "local debug spawn resolves the player identity")
                    T.equal(context.callback, "debug_companion_spawn",
                        "local debug spawn uses the companion identity context")
                    return "player:DebugAdmin:character-debug", "resolved"
                end,
            },
            Relationships = {
                SetInitialBaseline = function(npcID, targetKey, standing, at)
                    baselineCount = baselineCount + 1
                    baseline = {
                        npcID = npcID,
                        targetKey = targetKey,
                        standing = standing,
                        at = at,
                    }
                    return standing
                end,
            },
            NPCKnowledge = {
                DiscoverAllForPlayer = function(receivedPlayer, npcID, at, source, deferCommit)
                    disclosure = {
                        player = receivedPlayer,
                        npcID = npcID,
                        at = at,
                        source = source,
                        deferCommit = deferCommit,
                    }
                    return { revealed = { "identity.name" } }
                end,
                BuildPlayerSnapshotForPlayer = function(receivedPlayer, npcID)
                    knowledgeSnapshot = {
                        player = receivedPlayer,
                        npcID = npcID,
                    }
                    return { npcID = npcID, revision = 1 }
                end,
            },
            API = {
                Spawn = function(spec, prepare)
                    spawnCount = spawnCount + 1
                    spawned = spec
                    local record = { id = "local-debug-" .. tostring(spawnCount) }
                    if prepare then
                        local ok, reason = prepare(record)
                        if not ok then return nil, reason end
                    end
                    return record
                end,
            },
        }

        getSpecificPlayer = function() return player end
        getGameTime = function()
            return { getWorldAgeHours = function() return 123 end }
        end
        package.preload["PsychopatzCore/World/PsychopatzTeleport"] = function()
            return {}
        end

        T.load("ProjectHoomans", "server",
            "PNC/Networking/Handlers/ServerDebugCommandHandler/PNC_ServerDebugCommandHandler_Core.lua")
        T.load("ProjectHoomans", "client", "PNC/Networking/PNC_ClientActions.lua")

        T.equal(PNC.Client.SendDebug("spawn", {
            variant = "companion",
            tacticalClass = "colonist",
            equipmentSpawnMode = "melee",
        }), true, "local companion debug spawn succeeds")
        T.equal(spawned.tacticalClass, "neutral", "companion starts with a normal NPC definition")
        T.equal(assigned.id, "local-debug-1", "SP routes the spawned NPC through recruitment")
        T.equal(baseline.npcID, "local-debug-1",
            "local debug companion baseline targets the spawned NPC")
        T.equal(baseline.standing.approval, 75,
            "local debug companion uses Has-a-friend approval")
        T.equal(baseline.standing.respect, 65,
            "local debug companion uses Has-a-friend respect")
        T.equal(baseline.standing.familiarity, 90,
            "local debug companion uses Has-a-friend familiarity")
        T.equal(disclosure.source, "lifelong_relationship",
            "local debug companion uses the lifelong disclosure source")
        T.equal(disclosure.deferCommit, true,
            "local debug companion defers disclosure commit")
        T.equal(knowledgeSnapshot.npcID, "local-debug-1",
            "local debug companion builds its knowledge snapshot")
        T.equal(knowledgeSend.snapshot.npcID, "local-debug-1",
            "local debug companion sends its knowledge snapshot")

        PNC.Client.SendDebug("spawn", {
            variant = "neutral",
            tacticalClass = "neutral",
        })
        T.equal(baselineCount, 1,
            "neutral debug spawn does not receive companion relationship state")

        PNC.Recruitment.Assign = function() return false, "membership_rejected" end
        T.equal(PNC.Client.SendDebug("spawn", { tacticalClass = "colonist" }), false,
            "local debug spawn reports recruitment failure")
        T.equal(baselineCount, 1, "failed recruit receives no companion initialization")

        -- Any multiplayer client context, including hosted/listen configurations,
        -- must use the authoritative debug command instead of local PNC.API.Spawn.
        local sent
        isClient = function() return true end
        isServer = function() return true end
        sendClientCommand = function(receivedPlayer, module, command, args)
            sent = {
                player = receivedPlayer,
                module = module,
                command = command,
                args = args,
            }
        end
        local beforeNetworkSpawn = spawnCount
        T.equal(PNC.Client.SendDebug("spawn", {
            variant = "hostile",
            tacticalClass = "hostile",
            x = 44, y = 55, z = 0,
        }), true, "multiplayer debug spawn request was not sent")
        T.equal(spawnCount, beforeNetworkSpawn,
            "multiplayer debug spawn executed local PNC.API.Spawn")
        T.equal(sent.player, player, "debug spawn used the wrong player")
        T.equal(sent.module, PNC.Const.MODULE, "debug spawn module")
        T.equal(sent.command, PNC.Const.CMD_DEBUG, "debug spawn command")
        T.equal(sent.args.action, "spawn", "debug spawn action was not transported")
        T.equal(sent.args.tacticalClass, "hostile",
            "debug spawn tactical class was not transported")

        local directSpawnSource = T.read(
            "ProjectHoomans",
            "client",
            "PNC/Networking/ClientActions/PNC_ClientActions_Debug_Spawn.lua"
        )
        T.contains(directSpawnSource, "if isClient and isClient() == true then",
            "direct spawn handler lacks multiplayer transport defense")
    end)

    T.test("colonist_ui", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "shared" },
        })

        PNC = {}
        local Registry = T.load("ProjectHoomans", "client",
            "PNC/UI/Colonist/PNC_ColonistRegistry.lua")

        local late = Registry.Register({ id = "future", order = 30 })
        local first = Registry.Register({ id = "needs", order = 10 })
        local middle = Registry.Register({ id = "skills", order = 20 })
        T.truthy(late, "future colonist tab registration failed")
        T.truthy(first, "needs colonist tab registration failed")
        T.truthy(middle, "second colonist tab registration failed")
        T.falsy(Registry.Register({ id = "needs", order = 5 }),
            "duplicate colonist tab registration was accepted")
        T.equal(Registry.All()[1].id, "needs", "colonist tabs ignore explicit order")
        T.equal(Registry.All()[2].id, "skills", "colonist tabs are not sorted")
        T.equal(Registry.All()[3].id, "future", "colonist tab order is unstable")
        T.equal(Registry.Get("skills"), Registry.All()[2],
            "colonist tab lookup is not canonical")
        T.truthy(PNC.ColonistUI.RegisterTab,
            "colonist injection API is not exposed")

        local registrySource = T.read("ProjectHoomans", "client",
            "PNC/UI/Colonist/PNC_ColonistRegistry.lua")
        local tabsSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Colonist/PNC_ColonistTabs.lua")
        local controllerSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Colonist/PNC_ColonistController.lua")
        local activitiesSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Colonist/PNC_ColonistActivities.lua")
        local selectorSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Colonist/PNC_ColonistSelector.lua")
        local componentsSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Shared/PNC_ColonyUIComponents.lua")
        local sharedSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Shared/PNC_ColonyUIShared.lua")
        local windowSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Colonist/PNC_ColonistWindow.lua")
        local hubSource = T.read("ProjectHoomans", "client",
            "PNC/Integrations/PNC_PsychopatzCoreDebug.lua")
        local compositionSource = T.read("ProjectHoomans", "client",
            "PNC/Composition/PNC_ClientComposition.lua")
        T.contains(registrySource, "Registry.Revision",
            "colonist registry has no dynamic injection revision")
        T.contains(controllerSource, "Selector.Create",
            "colonist shell has no reusable roster selector")
        T.contains(selectorSource, "ActivityPresentation.Current",
            "colonist selector does not use canonical activity information")
        T.contains(selectorSource, "PNC_ColonistActivityPresentation",
            "colonist selector does not import the activity formatter")
        T.contains(selectorSource, "Shared.RosterIndicators",
            "colonist selector does not project roster problem indicators")
        T.falsy(selectorSource:find("Shared.WorstNeed", 1, true),
            "colonist selector still projects a single textual need")
        T.contains(componentsSource, "drawTextureScaledAspect",
            "colonist roster does not render problem icons")
        T.contains(componentsSource, "updateRosterTooltip",
            "colonist roster does not provide icon hover tooltips")
        T.contains(componentsSource, "ROSTER_ICON_SIZE = 22",
            "colonist roster icons were not enlarged")
        T.contains(sharedSource, "Moodles/32/",
            "colonist roster does not use vanilla Moodle assets")
        T.falsy(componentsSource:find("UI.DrawBadge", 1, true),
            "colonist roster still renders the redundant severity badge")
        T.contains(controllerSource, "SyncTabComponents",
            "colonist shell cannot initialize injected tab components")
        T.contains(controllerSource, "activeTabControlsPane",
            "colonist shell does not activate a tab-owned controls pane")
        T.falsy(controllerSource:find("tabControlsPane", 1, true),
            "colonist shell still owns a shared controls pane")
        T.falsy(activitiesSource:find("window.tabControlsPane", 1, true),
            "activities tab still depends on the shared controls pane")
        T.contains(tabsSource, "Presentation.BuildNeeds",
            "colonist needs tab does not use the tested needs presentation")
        T.contains(tabsSource, 'id = "activities"',
            "colonist activities tab is not registered")
        T.contains(tabsSource, 'id = "task"',
            "colonist task tab is not registered in the target UI")
        T.contains(tabsSource, 'id = "debug"',
            "colonist debug tab is not registered in the target UI")
        T.contains(tabsSource, "Debug.IsAvailable",
            "colonist debug tab has no authorization gate")
        T.contains(tabsSource, "PNC/UI/Colonist/PNC_ColonistTask",
            "colonist task tab imports the wrong presentation path")
        T.contains(controllerSource, "selectedPersonID",
            "colonist selection identity is not persisted")
        T.contains(controllerSource, "tabAvailabilitySignature",
            "colonist tabs do not react to authorization changes")
        T.contains(controllerSource, "isAvailable(definition, window)",
            "colonist controller does not filter unavailable tabs")
        T.contains(controllerSource, "Options.ApplySurfaceOpacity",
            "colonist panes do not follow command-hub content opacity")
        T.contains(windowSource, "WidgetWindow.Install",
            "colonist window has no reusable widget lifecycle")
        T.contains(windowSource, "Client.HasUpdate",
            "colonist window bypasses the snapshot update boundary")
        T.contains(windowSource, "taskBrainNpcID",
            "colonist task tab does not request the selected NPC brain")
        T.contains(windowSource, "persistenceKey = \"PNC.CommandHub.Colonist\"",
            "colonist window geometry is not persisted")
        T.contains(windowSource, "Controller.SyncTabs(self)",
            "colonist window does not refresh tab authorization")
        T.contains(windowSource, "function ColonistUI.OpenDebug",
            "debug hub has no Colonist DEBUG opener")
        T.contains(hubSource, "PNC.ColonistUI.OpenDebug",
            "debug hub still targets the removed standalone needs window")
        T.falsy(hubSource:find("PNC.NeedsDebugUI.Toggle", 1, true),
            "debug hub still invokes the removed standalone needs window")
        T.contains(compositionSource, "PNC/UI/Colonist/PNC_ColonistWindow",
            "colonist menu is missing from client composition")
        T.falsy(compositionSource:find("PNC/UI/Needs/PNC_NeedsDebugWindow", 1, true),
            "legacy needs debug window is still loaded in client composition")

        PNC.Translation = {
            GetKey = function(_, fallback) return fallback end,
            TrFormat = function(_, fallback) return fallback end,
        }
        PNC.NeedsDefinitions = {
            GetLevel = function() return "NORMAL" end,
        }
        getItemNameFromFullType = function(fullType)
            return tostring(fullType):match("([^%.]+)$")
        end
        local shared = T.load("ProjectHoomans", "client",
            "PNC/UI/Shared/PNC_ColonyUIShared.lua")
        local missingIndicators = shared.RosterIndicators({
            actionInformation = {
                workItemDiagnostic = {
                    operation = "LUMBER",
                    ok = false,
                    state = "WAITING_FOR_WORK_ITEM",
                    reason = "no_valid_candidate",
                    role = "primary_tool",
                    missingCandidates = { "Base.Axe", "Base.HandAxe" },
                },
            },
        })
        T.equal(missingIndicators[1].id, "missing_tool",
            "missing work tool does not create a roster indicator")
        T.equal(missingIndicators[1].texturePath,
            "media/ui/inventoryPanes/nocraft.png",
            "missing work tool uses the vanilla no-craft icon")
        T.contains(missingIndicators[1].tooltip, "Axe",
            "missing work tool tooltip does not name the required tool")
        T.contains(shared.ROSTER_ICON_PATHS.missing_tool, "nocraft.png",
            "missing work tool icon path is not registered")
        local readyIndicators = shared.RosterIndicators({
            actionInformation = {
                workItemDiagnostic = {
                    operation = "LUMBER", ok = true,
                    role = "primary_tool", selectedFullType = "Base.Axe",
                },
            },
        })
        T.equal(#readyIndicators, 0,
            "ready work item incorrectly shows a missing-tool indicator")
    end)

    T.test("context_debug", function()
        -- uses shared kernel T
        local function findOption(menu, name)
            local i
            for i = 1, #menu.options do
                if menu.options[i].name == name then
                    return menu.options[i]
                end
            end
            return nil
        end

        local function newMenu()
            local menu = { options = {}, submenus = {} }
            function menu:addOption(label, target, callback)
                local option = { name = label, target = target, callback = callback }
                self.options[#self.options + 1] = option
                return option
            end
            function menu:addSubMenu(option, submenu)
                option.submenu = submenu
                self.submenus[#self.submenus + 1] = submenu
            end
            return menu
        end

        local CLIENT_ROOT = T.path("ProjectHoomans", "client", "")
        local debugAuthorized = false
        local registeredProvider
        local sent = {}
        local anchorTarget
        local simulatedShot
        local simulationActive = false
        local inspectorTarget

        PNC = {
            Const = {
                ORDER_FOLLOW = "follow",
                ORDER_GUARD = "guard",
                ORDER_PATROL = "patrol",
                ORDER_ROAM = "roam",
                ORDER_HOSTILE_HUNT = "hostile_hunt",
                ROAM_MODE_AREA = "area",
                ROAM_DEFAULT_RADIUS = 10,
                ROAM_TARGET_RADIUS = 2,
            },
            Client = {
                CanUseDebug = function() return debugAuthorized end,
                SendDebug = function(action, payload)
                    sent[#sent + 1] = { action = action, payload = payload }
                end,
            },
            NameplateFirearmAnchor = {
                SetTarget = function(body, id, playerIndex)
                    anchorTarget = {
                        body = body,
                        id = id,
                        playerIndex = playerIndex,
                    }
                end,
                ToggleTarget = function(body, id, playerIndex)
                    anchorTarget = {
                        body = body,
                        id = id,
                        playerIndex = playerIndex,
                    }
                end,
            },
            ClientFirearmEffects = {
                IsSimulationActive = function()
                    return simulationActive
                end,
                ToggleSimulation = function(body, id, playerIndex)
                    simulationActive = not simulationActive
                    simulatedShot = {
                        body = body,
                        id = id,
                        playerIndex = playerIndex,
                    }
                end,
            },
            NPCCoordinateDebugUI = {
                Open = function(body, id, playerIndex)
                    inspectorTarget = {
                        body = body,
                        id = id,
                        playerIndex = playerIndex,
                    }
                end,
            },
            ContextHub = {
                RegisterProvider = function(provider)
                    registeredProvider = provider
                end,
            },
            Network = {
                ClientState = {
                    snapshots = {
                        npc_one = {
                            healthState = "incapacitated",
                            canRevive = true,
                            bodyHealth = {
                                infection = { active = true, stage = "fever" },
                                wounds = {
                                    Hand_L = {
                                        bandaged = true,
                                        bandageDirty = false,
                                    },
                                },
                            },
                        },
                    },
                },
            },
            NPCWounds = {
                Parts = {
                    Hand_L = { label = "Left Hand" },
                },
            },
        }

        -- Simulate a missing/stale translation table: PZ returns the key verbatim.
        getText = function(key) return key end
        ISContextMenu = { getNew = function() return newMenu() end }

        T.load(CLIENT_ROOT .. "PNC/UI/Context/Providers/PNC_ContextProvider_Debug.lua")

        T.equal(registeredProvider.id, "debug", "debug provider registered")
        T.equal(registeredProvider.isEnabled(), false, "provider hidden without debug authorization")
        local unauthorizedMenu = newMenu()
        registeredProvider.addOptions(unauthorizedMenu, { id = "npc_one" }, {}, {})
        T.equal(#unauthorizedMenu.options, 0,
            "debug provider refuses direct option construction without authorization")
        debugAuthorized = true
        T.equal(registeredProvider.isEnabled(), true, "provider enabled with debug authorization")

        local menu = newMenu()
        local selectedBody = {}
        registeredProvider.addOptions(
            menu,
            { id = "npc_one", zombie = selectedBody },
            {},
            { playerNum = 0 }
        )

        T.equal(#menu.options, 1, "debug commands are grouped under one NPC submenu entry")
        T.equal(menu.options[1].name, "Debug", "debug submenu uses a readable fallback label")
        local debugMenu = menu.options[1].submenu
        T.equal(debugMenu ~= nil, true, "debug submenu attached")
        T.equal(findOption(debugMenu, "Force Live") ~= nil, true, "debug action moved into debug submenu")
        T.equal(findOption(debugMenu, "Debug Bandage All (Free)") ~= nil, true,
            "missing translation falls back to readable bandage-all label")
        T.equal(findOption(debugMenu, "Orders") ~= nil, true, "debug orders remain available")
        T.equal(findOption(debugMenu, "Combat") ~= nil, true, "debug combat controls remain available")
        T.equal(
            findOption(debugMenu, "Animation Studio") ~= nil,
            true,
            "Animation Studio is the unified animation/scene/prop debug entry point"
        )
        T.falsy(
            findOption(debugMenu, "Animation Scene Lab"),
            "retired standalone scene lab was removed"
        )
        T.falsy(
            findOption(debugMenu, "NPC Presentation Lab"),
            "retired standalone NPC presentation lab was removed"
        )
        T.falsy(
            findOption(debugMenu, "Player Animation Lab"),
            "retired standalone player animation lab was removed"
        )
        T.falsy(
            findOption(debugMenu, "Debug: Firearm Anchor Probe"),
            "old standalone firearm anchor probe was removed"
        )
        T.falsy(
            findOption(debugMenu, "Debug: Start Firearm Simulation"),
            "old standalone firearm simulation was removed"
        )
        T.falsy(
            findOption(debugMenu, "Debug: NPC Coordinate Inspector"),
            "old standalone coordinate inspector was removed"
        )
        local infectionOption = findOption(debugMenu, "Infection")
        T.equal(infectionOption ~= nil, true, "infection debug submenu missing")
        local clearOption = findOption(infectionOption.submenu, "Clear Knox Infection")
        T.equal(clearOption ~= nil, true, "infection clear action missing")
        T.equal(clearOption.notAvailable, false, "infection clear disabled for infected NPC")
        clearOption.callback()
        T.equal(sent[1].action, "clear_infection", "world menu infection clear action")
        T.equal(sent[1].payload.id, "npc_one", "world menu infection clear NPC")
        local sentCount = #sent
        debugAuthorized = false
        clearOption.callback()
        T.equal(#sent, sentCount, "stale debug option is gated at callback time")
        debugAuthorized = true

        local bandageOption = findOption(debugMenu, "Bandage State")
        T.equal(bandageOption ~= nil, true, "bandage debug submenu missing")
        local almostDirty = findOption(
            bandageOption.submenu,
            "Make Almost Dirty: Left Hand"
        )
        T.equal(almostDirty ~= nil, true, "almost-dirty bandage action missing")
        almostDirty.callback()
        T.equal(sent[2].action, "bandage_almost_dirty", "world menu almost-dirty action")
        T.equal(sent[2].payload.partId, "Hand_L", "world menu almost-dirty part")
    end)

    T.test("debug_hub_settings_location", function()
        -- uses shared kernel T
        local FILE =
            T.path("ProjectHoomans", "client", "PNC/")
            .. "Integrations/PNC_PsychopatzCoreDebug.lua"

        local tools = {
            ["pnc.settings"] = { id = "pnc.settings" },
            ["pnc.communityOverlay"] = { id = "pnc.communityOverlay" },
            ["pnc.factionOverlay"] = { id = "pnc.factionOverlay" },
        }
        local translationRequests = {}

        PsychopatzCore = {
            DebugHub = {
                RegisterTool = function(definition)
                    tools[definition.id] = definition
                    return definition
                end,
                UnregisterTool = function(id)
                    tools[id] = nil
                end,
            },
        }
        PNC = {
            ConversationDebugUI = { Toggle = function() end },
            AudioDebugUI = { Toggle = function() end },
            NPCMonitor = { Toggle = function() end },
            UniqueNPCDebugUI = { Toggle = function() end },
            UniqueNPCEditorUI = { Toggle = function() end },
            CommunityDebugUI = { Toggle = function() end },
            ColonistUI = { OpenDebug = function() end },
            DirectorDebugUI = { Toggle = function() end },
            WorldEffectDebugUI = { Toggle = function() end },
            RelationshipDebugUI = { Toggle = function() end },
            KnowledgeDebugUI = { Open = function() end },
            WorldKnowledgeDebugUI = { Open = function() end },
            NPCTraitDebugUI = { Toggle = function() end },
            FactionDebugUI = { Toggle = function() end },
            FactionDebugOverlay = { Toggle = function() end },
            SemanticSocialDirectorDebugUI = { Open = function() return {} end },
            Client = { CanUseDebug = function() return true end },
            Translation = {
                GetKey = function(key, fallback)
                    translationRequests[key] = fallback
                    return "[TL] " .. key
                end,
            },
            Settings = { Toggle = function() end },
        }

        package.preload["PsychopatzCore/UI/PsychopatzDebugHubWindow"] =
            function() return PsychopatzCore.DebugHub end

        T.load(FILE)

        local metadata = {
            { id = "pnc.conversations", name = "ConversationBlocks" },
            { id = "pnc.audio", name = "Audio" },
            { id = "pnc.animationStudio", name = "AnimationStudio" },
            { id = "pnc.npcMonitor", name = "NPCMonitor" },
            { id = "pnc.uniqueNPCs", name = "UniqueNPCRegistry" },
            { id = "pnc.uniqueNPCEditor", name = "UniqueNPCCreator" },
            { id = "pnc.communities", name = "CommunityInspector" },
            { id = "pnc.needs", name = "ColonistDebug" },
            { id = "pnc.abstractDirector", name = "WorldDirector" },
            { id = "pnc.worldEffects", name = "WorldEffects" },
            { id = "pnc.relationships", name = "RelationshipInspector" },
            { id = "pnc.knowledge", name = "KnowledgeLab" },
            { id = "pnc.worldKnowledge", name = "WorldKnowledge" },
            { id = "pnc.npcTraits", name = "NPCTraitRegistry" },
            { id = "pnc.factions", name = "FactionInspector" },
            { id = "pnc.socialDirectorAudit", name = "SocialDirectorAudit" },
        }

        for _, entry in ipairs(metadata) do
            local definition = T.truthy(tools[entry.id], entry.id .. " debug tool missing")
            local titleKey = "UI_PNC_DebugHub_" .. entry.name .. "_Title"
            local descriptionKey = "UI_PNC_DebugHub_" .. entry.name .. "_Description"
            T.equal(definition.title, "[TL] " .. titleKey,
                entry.id .. " title did not use the translation facade")
            T.equal(definition.description, "[TL] " .. descriptionKey,
                entry.id .. " subtitle did not use the translation facade")
            T.truthy(translationRequests[titleKey], titleKey .. " was not requested")
            T.truthy(translationRequests[descriptionKey],
                descriptionKey .. " was not requested")
        end

        T.truthy(tools["pnc.npcMonitor"], "NPC monitor debug tool missing")
        T.truthy(tools["pnc.uniqueNPCs"], "unique NPC debug tool missing")
        T.truthy(tools["pnc.relationships"],
            "relationship inspector debug tool missing")
        T.truthy(tools["pnc.factions"],
            "faction inspector debug tool missing")
        local socialAudit = T.truthy(tools["pnc.socialDirectorAudit"],
            "Social Director audit debug tool missing")
        T.equal(socialAudit.surface, "global",
            "Social Director audit leaked onto a scoped Debug Hub surface")
        T.truthy(socialAudit.available(),
            "Social Director audit was unavailable despite debug access")
        T.truthy(socialAudit.action(),
            "Social Director audit action did not open its window")
        T.equal(tools["pnc.settings"], nil,
            "Project Hoomans settings remained in debug hub")
        T.equal(tools["pnc.communityOverlay"], nil,
            "community overlay remained in debug hub")
        T.equal(tools["pnc.factionOverlay"], nil,
            "faction overlay remained in debug hub")
    end)

    T.test("debug_spawn_menu", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "client", "")

        local function newMenu()
            local menu = { options = {}, submenus = {} }
            function menu:addOption(label, target, callback, ...)
                local option = {
                    name = label,
                    target = target,
                    callback = callback,
                    params = { ... },
                }
                self.options[#self.options + 1] = option
                return option
            end
            function menu:addSubMenu(option, submenu)
                option.submenu = submenu
                self.submenus[#self.submenus + 1] = submenu
            end
            return menu
        end

        local debugAuthorized = false
        local sent
        PNC = {
            Client = {
                CanUseDebug = function() return debugAuthorized end,
                SendDebug = function(action, payload)
                    sent = { action = action, payload = payload }
                    return true
                end,
            },
        }
        getText = function(key) return key end
        ISContextMenu = { getNew = function() return newMenu() end }

        T.load(ROOT .. "PNC/UI/Context/PNC_DebugSpawnMenu.lua")

        local context = newMenu()
        local square = {
            getX = function() return 10 end,
            getY = function() return 20 end,
            getZ = function() return 0 end,
        }
        T.equal(PNC.DebugSpawnMenu.Add(context, square), nil,
            "spawn debug menu hidden without authorization")
        debugAuthorized = true
        local root = PNC.DebugSpawnMenu.Add(context, square)
        T.equal(context.options[1].name, "[Debug] Spawn Hoomans", "spawn root")
        T.equal(#root.options, 2, "spawn mode submenu count (Single/Group)")
        T.equal(root.options[1].name, "Single", "single submenu")
        T.equal(root.options[2].name, "Group", "group submenu")
        local singleMenu = root.options[1].submenu
        T.equal(#singleMenu.options, 3, "faction submenu count")
        T.equal(singleMenu.options[1].name, "Companion", "companion submenu")
        T.equal(singleMenu.options[2].name, "Neutral", "neutral submenu")
        T.equal(singleMenu.options[3].name, "Hostile", "hostile submenu")

        local function choose(factionIndex, equipmentIndex)
            local option = singleMenu.options[factionIndex].submenu.options[equipmentIndex]
            option.callback(option.target, unpack(option.params))
        end

        for factionIndex = 1, 3 do
            T.equal(#singleMenu.options[factionIndex].submenu.options, 4,
                "equipment choices for faction " .. tostring(factionIndex))
        end

        debugAuthorized = false
        choose(1, 2)
        T.equal(sent, nil, "stale spawn option is gated at callback time")
        debugAuthorized = true
        choose(1, 2)
        T.equal(sent.action, "spawn", "companion debug action")
        T.equal(sent.payload.tacticalClass, "colonist",
            "companion tactical class payload")
        T.equal(sent.payload.equipmentSpawnMode, "melee", "companion melee override")

        choose(2, 3)
        T.equal(sent.payload.tacticalClass, "neutral",
            "neutral tactical class payload")
        T.equal(sent.payload.equipmentSpawnMode, "ranged", "neutral ranged override")

        choose(3, 4)
        T.equal(sent.payload.tacticalClass, "hostile",
            "hostile tactical class payload")
        T.equal(sent.payload.equipmentSpawnMode, "both", "hostile both override")

        choose(2, 1)
        T.equal(sent.payload.equipmentSpawnMode, nil, "sandbox chance mode has no override")
        T.equal(sent.payload.x, 10, "spawn square x")
        T.equal(sent.payload.y, 20, "spawn square y")
    end)

    T.test("job_requirements", function()
        -- uses shared kernel T
        local Registry = T.load("ProjectHoomans", "shared",
            "PNC/Core/Production/WorkItems/PNC_JobRequirements.lua")

        T.truthy(Registry.All, "job requirement registry has no ordered listing")
        T.equal(Registry.All()[1], "LUMBER",
            "job requirement listing does not preserve registration order")
        T.equal(Registry.All()[2], "FISHING",
            "job requirement listing omits fishing")
        T.equal(Registry.All()[3], "FARMING",
            "job requirement listing omits farming")

        local farmingDefinition = Registry.Get("farming")
        T.truthy(farmingDefinition, "farming requirement definition registered")
        T.equal(#farmingDefinition.requirements, 1,
            "farming exposes one primary digging tool requirement")
        local farmingReq = farmingDefinition.requirements[1]
        T.equal(farmingReq.role, "primary_tool", "farming requirement role")
        T.equal(farmingReq.equipSlot, "primary", "farming equips digging tool")
        T.truthy(farmingReq.durable, "farming digging tool is durable")
        T.equal(farmingReq.validator, "farming_tool", "farming tool validator id")
        T.equal(farmingReq.candidates[1], "Base.HandFork",
            "farming includes hand fork candidate")
        T.equal(farmingReq.candidates[2], "Base.Trowel",
            "farming includes trowel candidate")
        T.equal(farmingReq.candidates[7], "Base.GardenHoe",
            "farming includes garden hoe candidate")

        local definition = Registry.Get("lumber")
        T.truthy(definition, "lumber requirement definition registered")
        T.equal(#definition.requirements, 1,
            "lumber exposes one primary requirement")
        local requirement = definition.requirements[1]
        T.equal(requirement.role, "primary_tool", "lumber requirement role")
        T.equal(requirement.equipSlot, "primary", "lumber equips the tool")
        T.truthy(requirement.durable, "lumber tool is durable")
        T.equal(requirement.candidates[1], "Base.Axe",
            "lumber prefers the canonical axe item")

        local described = Registry.Describe("LUMBER")
        T.equal(described.requirements[1].candidates[2], "Base.HandAxe",
            "requirement descriptions are serializable copies")
        described.requirements[1].candidates[1] = "Changed"
        T.equal(Registry.Get("LUMBER").requirements[1].candidates[1], "Base.Axe",
            "requirement descriptions do not mutate the registry")
    end)

    T.test("knox_critical_suicide", function()
        -- Smoke test for cause-agnostic PNC.BehaviorSuicide pipeline:
        -- native BehaviorSystem ownership (victim + witness ticks), O(1) idle fast-path,
        -- built-in knox_critical cause (>= 90%, loaded handgun/rifle, headshot no-reanim),
        -- trait/stat probability, gender-aware pronouns, and custom event-driven causes
        -- (e.g. family loss) via RegisterCause + TryTrigger.
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = PNC or {}
        PNC.Const = { PRESENCE_LIVE = "live" }
        PNC.ConvoEngine = PNC.ConvoEngine or {}
        PNC.Core = {
            Now = function() return 10000 end,
            IsAuthority = function() return true end,
        }

        local Catalog = require "PNC/ConvoEngine/Dialogue/ResponseCatalog"
        T.load(T.path("ProjectHoomans", "server", "PNC/ConvoEngine/PNC_SemanticSpeechPerformance_Cues.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Behaviors/PNC_Behavior_Suicide.lua"))

        local Suicide = PNC.BehaviorSuicide
        local Cues = PNC.ConvoEngine.SpeechPerformance

        -- 1. Load Dialogue packs (including Knox virus pools) with zero errors
        local diag = require("tests.dialogue_test_loader").loadAll()
        T.equal(#(diag.errors or {}), 0,
            "Dialogue packs must load with zero errors: " .. table.concat(diag.errors or {}, "; "))

        local pool = Catalog.Get("semantic.companion.need_request")
        T.truthy(pool and type(pool.variants) == "table", "semantic.companion.need_request pool must exist")

        local function whenMatches(cond, expected)
            if cond == nil then return false end
            if type(cond) == "string" then return cond == expected end
            if type(cond) == "table" then
                if cond.eq == expected or cond.value == expected then return true end
                if cond[expected] == true then return true end
                for _, v in ipairs(cond) do
                    if v == expected then return true end
                end
            end
            return false
        end

        local function expandTokenExpr(expr, tokens)
            local base, filt = string.match(expr, "^([^|]+)|?(.*)$")
            local val = tokens[base]
            if val == nil then return "{" .. expr .. "}" end
            val = tostring(val)
            if filt == "cap" and #val > 0 then
                val = string.upper(string.sub(val, 1, 1)) .. string.sub(val, 2)
            end
            return val
        end

        local function resolveCompiledLine(role, style, tokens)
            local fallback = nil
            for _, cand in ipairs(pool.variants or {}) do
                local conds = cand.when or {}
                if whenMatches(conds.combatReactionRole or conds.role, role) then
                    local styleCond = conds.socialStyle or conds["actor.social_style"]
                    local line = cand.fallback or cand.text
                    if line then
                        if styleCond and style and whenMatches(styleCond, style) then
                            return (string.gsub(line, "{([%w_%.|]+)}", function(k) return expandTokenExpr(k, tokens) end))
                        elseif not styleCond then
                            fallback = line
                        end
                    end
                end
            end
            if fallback then
                return (string.gsub(fallback, "{([%w_%.|]+)}", function(k) return expandTokenExpr(k, tokens) end))
            end
            return nil
        end

        for _, role in ipairs({
            "suicide_resolve",
            "suicide_resolve_solo",
            "suicide_intervene",
            "suicide_insist",
            "suicide_comply",
            "suicide_mourn",
            "suicide_mourn_chime",
        }) do
            local sample = resolveCompiledLine(role, "warm", {
                ["listener.name"] = "Marcus",
                ["target.name"] = "Elena",
                ["target.he_she"] = "she",
                ["target.him_her"] = "her",
                ["target.his_her"] = "her",
                ["slot.weapon"] = "pistol",
            })
            T.truthy(sample and sample ~= "", "missing ConvoDSL line for role=" .. role)
            T.falsy(string.find(sample, "{", 1, true), "unresolved token leaked in role=" .. role .. ": " .. tostring(sample))
            T.truthy(Cues.ResolveCue({ poolID = "semantic.companion.need_request", role = role }),
                "missing SpeechPerformance cue for role=" .. role)
        end

        -- 2. Gender-aware pronouns
        local femaleTokens = Suicide.BuildPronounTokens({ name = "Elena", isFemale = true })
        T.equal(femaleTokens["target.he_she"], "she", "female subject pronoun mismatch")
        T.equal(femaleTokens["target.him_her"], "her", "female object pronoun mismatch")
        T.equal(femaleTokens["target.his_her"], "her", "female possessive pronoun mismatch")
        T.equal(femaleTokens["target.himself_herself"], "herself", "female reflexive pronoun mismatch")

        local maleTokens = Suicide.BuildPronounTokens({ name = "Marcus", isFemale = false })
        T.equal(maleTokens["target.he_she"], "he", "male subject pronoun mismatch")
        T.equal(maleTokens["target.him_her"], "him", "male object pronoun mismatch")
        T.equal(maleTokens["target.his_her"], "his", "male possessive pronoun mismatch")
        T.equal(maleTokens["target.himself_herself"], "himself", "male reflexive pronoun mismatch")

        -- 3. Firearm & ammo gating
        T.falsy(Suicide.FindFirearm({ id = "n1", equipment = { primaryFullType = "Base.Hammer" } }),
            "melee weapon must not qualify")
        T.falsy(Suicide.FindFirearm({
            id = "n_shells",
            inventory = { items = { s1 = { type = "Base.ShotgunShells", count = 12 } } },
        }), "Base.ShotgunShells ComboItem must never be misclassified as a firearm")
        T.falsy(Suicide.FindFirearm({
            id = "n_clip",
            inventory = { items = { c1 = { type = "Base.9mmClip", count = 1 } } },
        }), "magazine/clip must never be misclassified as a firearm")
        T.falsy(Suicide.FindFirearm({
            id = "n2",
            equipment = { primary = { fullType = "Base.Pistol", isRanged = true, currentAmmoCount = 0 } },
        }), "empty firearm must not qualify")
        local loadedPistol = Suicide.FindFirearm({
            id = "n3",
            equipment = { primary = { fullType = "Base.Pistol", isRanged = true, currentAmmoCount = 3 } },
        })
        T.truthy(loadedPistol and loadedPistol.kind == "handgun", "loaded pistol must classify as handgun")
        local loadedRifle = Suicide.FindFirearm({
            id = "n4",
            equipment = { primary = { fullType = "Base.HuntingRifle", isRanged = true, currentAmmoCount = 2 } },
        })
        T.truthy(loadedRifle and loadedRifle.kind == "rifle", "loaded hunting rifle must classify as rifle")

        -- Autonomous NPC (unlimited reserve) whose IsoZombie HandWeapon reports 0 ammo before first shot
        PNC.Firearms = {
            HasUnlimitedReserve = function(rec) return rec.recruited ~= true end,
        }
        local strangerZeroAmmoGun = Suicide.FindFirearm({
            id = "stranger_1",
            recruited = false,
            equipment = { primary = { fullType = "Base.Pistol", isRanged = true, currentAmmoCount = 0 } },
        })
        T.truthy(strangerZeroAmmoGun and strangerZeroAmmoGun.kind == "handgun",
            "autonomous NPC with unlimited reserve must qualify even when live HandWeapon ammo is 0")

        -- Canonical persistent inventory map (record.inventory.items)
        local mapInvGun = Suicide.FindFirearm({
            id = "inv_map_1",
            recruited = true,
            inventory = {
                items = {
                    item_1 = { type = "Base.Revolver_Short", ammoCount = 4 },
                },
            },
        })
        T.truthy(mapInvGun and mapInvGun.kind == "handgun" and mapInvGun.weaponLabel == "revolver",
            "record.inventory.items map must be scanned for firearms")
        PNC.Firearms = nil

        -- 4. Trait & stat probability scaling
        local braveChance = Suicide.ComputeChance({
            traits = { "iron_nerves", "protective" },
            personality = { courage = 0.85, altruism = 0.85 },
            needs = { stress = 0.80, pain = 0.80 },
        }, { baseChance = 0.25, urgency = 0.5, hasWitness = true })

        local timidChance = Suicide.ComputeChance({
            traits = { "cowardly", "hardy" },
            personality = { courage = 0.20, altruism = 0.20 },
            needs = { stress = 0.10, pain = 0.10 },
        }, { baseChance = 0.25, urgency = 0.0, hasWitness = false })

        T.truthy(braveChance > timidChance + 0.30, "brave/altruistic/stressed NPC should have much higher chance")

        -- 5. Full native BehaviorSystem ownership flow for knox_critical (>= 90%)
        local delivered = {}
        local animRequests = {}
        local clearedInfections = {}
        local killedRecords = {}
        local soundsPlayed = {}
        local bloodSplats = 0

        local fakePistol = {
            fullType = "Base.Pistol",
            isRanged = function() return true end,
            getFullType = function() return "Base.Pistol" end,
            getCurrentAmmoCount = function(self) return self._ammo end,
            setCurrentAmmoCount = function(self, n) self._ammo = n end,
            isRoundChambered = function() return false end,
            getSwingSound = function() return "M9Shoot" end,
            getSoundRadius = function() return 50 end,
            getSoundVolume = function() return 80 end,
            _ammo = 4,
        }

        local victimBody = {
            isFemale = function() return true end,
            getPrimaryHandItem = function() return fakePistol end,
            playSound = function(_, snd) soundsPlayed[#soundsPlayed + 1] = snd end,
            addWorldSoundUnlessInvisible = function() end,
            splatBloodFloorBig = function() bloodSplats = bloodSplats + 1 end,
        }

        local victim = {
            id = "npc_elena",
            name = "Elena",
            isFemale = true,
            alive = true,
            presenceState = "live",
            x = 10, y = 10, z = 0,
            groupId = "grp_1",
            zombie = victimBody,
            traits = { "iron_nerves", "protective" },
            health = {
                state = "normal",
                body = {
                    infection = { active = true, progress = 0.93, stage = "terminal" },
                },
            },
        }

        local witness1 = {
            id = "npc_marcus",
            name = "Marcus",
            isFemale = false,
            alive = true,
            presenceState = "live",
            x = 12, y = 10, z = 0,
            groupId = "grp_1",
            needs = { stress = 0.1 },
            socialStyle = "warm",
        }

        local witness2 = {
            id = "npc_sara",
            name = "Sara",
            isFemale = true,
            alive = true,
            presenceState = "live",
            x = 13, y = 11, z = 0,
            groupId = "grp_1",
            needs = { stress = 0.1 },
            socialStyle = "warm",
        }

        local registryList = { victim, witness1, witness2 }
        PNC.Registry = {
            ForEach = function(fn)
                for _, r in ipairs(registryList) do fn(r) end
            end,
            Get = function(id)
                for _, r in ipairs(registryList) do
                    if tostring(r.id) == tostring(id) then return r end
                end
                return nil
            end,
        }

        PNC.ConvoEngine.SpeechTransport = {
            ResolveLine = function(speaker, req)
                local line = resolveCompiledLine(req.role, speaker.socialStyle or "warm", req.tokens or {})
                return line, { realizationID = "test." .. tostring(req.role), poolID = req.poolID }
            end,
            Deliver = function(speaker, now, payload)
                delivered[#delivered + 1] = {
                    speakerId = speaker.id,
                    role = payload.context and payload.context.beatRole,
                    text = payload.text,
                    now = now,
                }
                return 1
            end,
        }

        PNC.AnimationScenes = {
            Request = function(rec, body, sceneId, opts)
                animRequests[#animRequests + 1] = { npcId = rec.id, sceneId = sceneId, props = opts and opts.props }
                return true
            end,
        }

        PNC.NPCWounds = {
            ClearInfection = function(rec, reason)
                clearedInfections[#clearedInfections + 1] = { npcId = rec.id, reason = reason }
                rec.health.body.infection = nil
                return true
            end,
        }

        PNC.Health = {
            Kill = function(rec, body, reason)
                rec.alive = false
                rec.deathReason = reason
                killedRecords[#killedRecords + 1] = { npcId = rec.id, reason = reason }
                return true
            end,
        }

        -- t = 10000: Native per-NPC BehaviorSystem tick triggers knox_critical
        T.truthy(Suicide.Tick(victim, victimBody, 10000, { forceEval = true, rollFn = function() return 0.01 end }),
            "Suicide.Tick must claim behavior ownership when triggered")
        T.equal(delivered[1].role, "suicide_resolve", "Phase 1 must emit suicide_resolve")
        T.truthy(witness1.runtime and witness1.runtime.suicideWitness ~= nil, "primary witness must be bound")
        T.truthy(witness2.runtime and witness2.runtime.suicideWitness ~= nil, "secondary witness must be bound")

        -- Witnesses hold behavior ownership while watching
        T.truthy(Suicide.Tick(witness1, nil, 11000), "witness must hold ownership during sequence")
        T.equal(witness1.activeJob, "SuicideWitness", "witness activeJob must be SuicideWitness")

        -- Phase 2 -> 3 -> 4 -> 5 -> 6 via victim's native behavior tick
        Suicide.Tick(victim, victimBody, 12300)
        T.equal(delivered[2].role, "suicide_intervene", "Phase 2 must emit suicide_intervene")
        T.equal(delivered[2].speakerId, "npc_marcus", "primary witness intervenes")

        Suicide.Tick(victim, victimBody, 14600)
        T.equal(delivered[3].role, "suicide_insist", "Phase 3 must emit suicide_insist")

        Suicide.Tick(victim, victimBody, 16700)
        T.equal(delivered[4].role, "suicide_comply", "Phase 4 must emit suicide_comply")

        Suicide.Tick(victim, victimBody, 18600)
        T.equal(#animRequests, 1, "Phase 5 must request suicide animation scene")
        T.truthy(string.find(animRequests[1].sceneId, "^suicide%.handgun"), "must play handgun suicide scene")

        Suicide.Tick(victim, victimBody, 19500)
        T.equal(#soundsPlayed, 1, "must play gunshot sound")
        T.equal(bloodSplats, 1, "must splat blood")
        T.equal(fakePistol._ammo, 3, "must consume 1 round")
        T.equal(#clearedInfections, 1, "knox_critical onBeforeKill must clear infection")
        T.equal(victim.alive, false, "victim must be dead")
        T.equal(killedRecords[1].reason, "knox_suicide", "deathReason must be knox_suicide")

        -- Even after victim is dead & retired, witnesses mourn on their OWN native BehaviorSystem ticks!
        Suicide.Tick(witness1, nil, 21400)
        T.equal(delivered[5].role, "suicide_mourn", "primary witness must mourn on its own tick")
        T.truthy(string.find(delivered[5].text, "Elena", 1, true), "mourn line must name victim")
        T.truthy(string.find(string.lower(delivered[5].text), "she", 1, true), "mourn line must use female pronoun 'she'")
        T.falsy(witness1.runtime.suicideWitness, "primary witness ownership must release after mourning")
        T.truthy(witness1.needs.stress > 0.25, "witness stress should increase from grief")

        Suicide.Tick(witness2, nil, 23100)
        T.equal(delivered[6].role, "suicide_mourn_chime", "secondary witness must chime mourn on its own tick")
        T.falsy(witness2.runtime.suicideWitness, "secondary witness ownership must release after mourning")

        -- 6. Agnostic extensibility: custom event-driven cause (e.g., family member loss) without Knox infection
        T.truthy(Suicide.RegisterCause("family_loss_test", {
            priority = 80,
            baseChance = 0.40,
            deathReason = "grief_suicide",
        }), "custom cause must register cleanly")

        local grievingNpc = {
            id = "npc_grief",
            name = "David",
            isFemale = false,
            alive = true,
            presenceState = "live",
            x = 50, y = 50, z = 0,
            equipment = { primary = { fullType = "Base.HuntingRifle", isRanged = true, currentAmmoCount = 2 } },
            health = { state = "normal", body = {} }, -- NOT infected with Knox!
        }

        local okTrigger = Suicide.TryTrigger(grievingNpc, nil, "family_loss_test", {
            now = 30000,
            urgency = 0.9,
            force = true,
        })
        T.truthy(okTrigger, "event-driven TryTrigger must work for non-Knox custom causes")
        T.equal(grievingNpc.runtime.suicideState.causeId, "family_loss_test", "state must record custom causeId")
        T.equal(grievingNpc.runtime.suicideState.sceneId, "suicide.rifle", "rifle must pick suicide.rifle scene")

        -- Execute & kill through custom cause without touching Knox wounds
        Suicide.Tick(grievingNpc, nil, 32500) -- execute
        Suicide.Tick(grievingNpc, nil, 34000) -- shot_kill
        T.equal(grievingNpc.alive, false, "custom cause must execute kill")
        T.equal(grievingNpc.deathReason, "grief_suicide", "custom cause deathReason must be preserved")
        T.equal(#clearedInfections, 1, "non-Knox cause must not invoke Knox ClearInfection hook")

        Suicide.UnregisterCause("family_loss_test")

        -- 7. Dedicated SuicideAudit channel: zero logs when disabled, structured logs when enabled
        local auditLogs = {}
        PNC.PerformanceScalingDiagnostics = {
            SuicideAuditEnabled = false,
            LogSuicideAudit = function(ev, fields)
                auditLogs[#auditLogs + 1] = { event = ev, fields = fields }
                return true
            end,
        }
        local auditNpc = {
            id = "npc_audit",
            name = "Alex",
            alive = true,
            presenceState = "live",
            equipment = { primaryFullType = "Base.Hammer" },
        }
        Suicide.TryTrigger(auditNpc, nil, "knox_critical", { now = 40000 })
        T.equal(#auditLogs, 0, "SuicideAudit must emit zero logs when disabled")

        PNC.PerformanceScalingDiagnostics.SuicideAuditEnabled = true
        Suicide.TryTrigger(auditNpc, nil, "knox_critical", { now = 40100 })
        T.equal(#auditLogs, 1, "SuicideAudit must log eval_skip when enabled")
        T.equal(auditLogs[1].event, "eval_skip", "audit event name must be eval_skip")

        -- 8. CompanionAmmoRealismEnabled: respects GetMagazineState and consumes bullet via PrepareShot
        local companionPreparedShots = 0
        PNC.Firearms = {
            HasUnlimitedReserve = function() return false end,
            UsesInventoryAmmo = function() return true end,
            GetMagazineState = function(rec)
                return {
                    ammoNotRequired = false,
                    unlimitedReserve = false,
                    count = rec._magCount or 0,
                    looseAmmo = rec._looseAmmo or 0,
                    ammoType = "Base.Bullets9mm",
                    itemID = "gun_1",
                }
            end,
            PrepareShot = function(rec)
                if (rec._magCount or 0) > 0 then
                    rec._magCount = rec._magCount - 1
                    companionPreparedShots = companionPreparedShots + 1
                    return true, "round_consumed", { count = rec._magCount }
                end
                return false, "out_of_ammo"
            end,
        }

        local dryCompanion = {
            id = "comp_dry",
            recruited = true,
            alive = true,
            presenceState = "live",
            _magCount = 0,
            _looseAmmo = 0,
            equipment = { primary = { fullType = "Base.Pistol", isRanged = true } },
        }
        T.falsy(Suicide.FindFirearm(dryCompanion),
            "companion with ammo realism ON and 0 mag + 0 loose ammo must be rejected")

        local loadedCompanion = {
            id = "comp_loaded",
            name = "Sam",
            recruited = true,
            alive = true,
            presenceState = "live",
            x = 80, y = 80, z = 0,
            _magCount = 2,
            _looseAmmo = 0,
            equipment = { primary = { fullType = "Base.Pistol", isRanged = true } },
            health = { state = "normal", body = { infection = { active = true, progress = 0.95 } } },
        }
        T.truthy(Suicide.TryTrigger(loadedCompanion, nil, "knox_critical", { now = 50000, force = true }),
            "companion with ammo realism ON and loaded mag must trigger")
        Suicide.Tick(loadedCompanion, nil, 52500) -- execute
        Suicide.Tick(loadedCompanion, nil, 53500) -- shot_kill
        T.equal(companionPreparedShots, 1, "suicide shot must consume 1 bullet via PNC.Firearms.PrepareShot")
        T.equal(loadedCompanion._magCount, 1, "companion magazine must decrement by 1 round")
        PNC.Firearms = nil

        -- 9. FirearmEffects.Emit + Build 42 gun ragdoll settle before final IsoDeadBody kill
        local fxEmits = 0
        PNC.FirearmEffects = {
            Emit = function(rec, shooter, target, weaponItem)
                fxEmits = fxEmits + 1
                return true, { shotId = "test_shot" }
            end,
        }
        local ragdollActive = false
        local hitCalled = false
        local ragdollWeapon = { fullType = "Base.Pistol", isRanged = function() return true end }
        local ragdollBody = {
            getPrimaryHandItem = function() return ragdollWeapon end,
            setBumpType = function() end,
            setUseless = function() end,
            setHitReaction = function() end,
            setHitForce = function() end,
            setHitFromBehind = function() end,
            setHealth = function() end,
            splatBloodFloorBig = function() end,
            Hit = function()
                hitCalled = true
                ragdollActive = true
            end,
            isRagdollSimulationActive = function() return ragdollActive end,
            isDead = function() return false end,
        }
        local ragdollNpc = {
            id = "npc_ragdoll",
            name = "Rick",
            alive = true,
            presenceState = "live",
            x = 90, y = 90, z = 0,
            zombie = ragdollBody,
            health = { state = "normal", body = { infection = { active = true, progress = 0.95 } } },
        }
        T.truthy(Suicide.TryTrigger(ragdollNpc, ragdollBody, "knox_critical", { now = 60000, force = true }),
            "ragdoll test NPC must trigger")
        Suicide.Tick(ragdollNpc, ragdollBody, 62500) -- execute
        Suicide.Tick(ragdollNpc, ragdollBody, 63500) -- shot_kill -> emits FX + starts ragdoll
        T.equal(fxEmits, 1, "must emit full gunshot FX via PNC.FirearmEffects.Emit")
        T.truthy(hitCalled, "must invoke live body Hit for Build 42 gun ragdoll")
        T.equal(ragdollNpc.runtime.suicideState.phase, "ragdoll_settle", "must enter ragdoll_settle phase")
        T.equal(ragdollNpc.alive, true, "must wait for ragdoll settle before retiring to static corpse")

        -- Ragdoll settles at +600ms -> finalizes kill cleanly
        ragdollActive = false
        Suicide.Tick(ragdollNpc, ragdollBody, 64100)
        T.equal(ragdollNpc.alive, false, "must finalize kill once ragdoll settles")
        T.falsy(ragdollNpc.runtime.suicideState, "suicideState must clear after finalizeKill")
        PNC.FirearmEffects = nil

        -- 10. CombatStance unholster + MP non-authority rejection
        local stanceCalls = 0
        local equipApplyCalls = 0
        PNC.CombatStance = {
            Maintain = function() stanceCalls = stanceCalls + 1; return true end,
            Clear = function() return true end,
        }
        PNC.Equipment = {
            Apply = function() equipApplyCalls = equipApplyCalls + 1; return true end,
        }
        local drawNpc = {
            id = "npc_draw",
            name = "Morgan",
            alive = true,
            presenceState = "live",
            x = 95, y = 95, z = 0,
            zombie = ragdollBody,
            equipment = { primary = { fullType = "Base.Pistol", isRanged = true, currentAmmoCount = 3 } },
        }
        T.truthy(Suicide.TryTrigger(drawNpc, ragdollBody, "knox_critical", { now = 70000, force = true }),
            "TryTrigger must succeed on authority")
        T.truthy(stanceCalls >= 1 and equipApplyCalls >= 1,
            "TryTrigger must draw weapon via PNC.CombatStance.Maintain + PNC.Equipment.Apply")

        -- Non-authority client must never mutate suicide state
        PNC.Core.IsAuthority = function() return false end
        local mpOk, mpReason = Suicide.TryTrigger(drawNpc, ragdollBody, "knox_critical", { now = 71000, force = true })
        T.falsy(mpOk, "non-authority client must not trigger suicide")
        T.equal(mpReason, "not_authority", "non-authority reason mismatch")
        PNC.Core.IsAuthority = function() return true end
        PNC.CombatStance = nil
        PNC.Equipment = nil
    end)

    T.test("llm_closed_ui_delivery", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.stubClientUI()

        local layout = {
            defaults = {},
            GetNormalized = function() return {} end,
        }
        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationLayout"] =
            function() return layout end
        local traceEvents = {}
        local reservations = {}
        local releases = {}
        local identityRequests = {}
        local companionOrders = {}
        local socialReactionAccepted = true
        local _, StoreManager = T.installMemoryStorage()
        PsychopatzCore = {
            Bridge = {
                GetRuntimeInfo = function() return { runtime_id = "test-runtime-1" } end,
            },
            DebugTrace = {
                IsEnabled = function() return true end,
                Record = function(event) traceEvents[#traceEvents + 1] = event end,
            },
            Conversation = {
                Layout = layout,
                History = {
                    Append = function() end,
                },
                Text = {
                    Resolve = function(value)
                        return type(value) == "table" and value.fallback or tostring(value or "")
                    end,
                },
            },
            BridgeBootstrap = {
                IsEnabled = function() return true end,
            },
        }
        require("tests.dialogue_test_loader").loadAll()
        PNC = {
            Network = { ClientState = { playerContext = { characterUUID = "player-one" } } },
            Client = {
                ReserveLLMRequest = function(npcID, token, requestID)
                    reservations[#reservations + 1] = {
                        npcID = npcID,
                        token = token,
                        requestID = requestID,
                    }
                    return true, "reserved"
                end,
                ReleaseLLMRequest = function(npcID, token, requestID, reason)
                    releases[#releases + 1] = {
                        npcID = npcID,
                        token = token,
                        requestID = requestID,
                        reason = reason,
                    }
                    return true, "released"
                end,
                ExecuteLLMSocialReaction = function()
                    if not socialReactionAccepted then
                        return false, "relationship_gate", {
                            replyContext = {
                                outcome = "rejected",
                                authoritative = true,
                                reason = "relationship_gate",
                            },
                        }
                    end
                    return true, "accepted"
                end,
                ExecuteCompanionCommand = function(commandID, npcID, scope, context)
                    companionOrders[#companionOrders + 1] = {
                        commandID = commandID,
                        npcID = npcID,
                        scope = scope,
                        requestID = context and context.requestID,
                        callID = context and context.callID,
                        origin = context and context.origin,
                    }
                    return true
                end,
                RequestNPCKnowledgeTopic = function(npcID, topicID)
                    identityRequests[#identityRequests + 1] = {
                        npcID = npcID,
                        topicID = topicID,
                    }
                    return true, "dispatched", "disclosure-1"
                end,
            },
            CompanionCommands = {
                List = function()
                    return { { id = "camp", clientOnly = false } }
                end,
                Get = function(commandID)
                    return commandID == "camp"
                        and { id = "camp", clientOnly = false }
                        or nil
                end,
            },
        }
        getCurrentSaveName = function() return "Save One" end
        getTimeInMillis = function() return 1000 end
        StoreManager.saveLocalText("core", "bridge/state/provider_state.json",
            '{"runtime_id":"test-runtime-1","status":"ready","ready":true,"heartbeat_ms":1000}')
        StoreManager.saveLocalText("core", "bridge/state/provider_state.ready.txt", "test-runtime-1")
        getGameTime = function()
            return { getWorldAgeHours = function() return 49 end }
        end

        T.load("ProjectHoomans", "client", "PNC/Integrations/PBrainZ/PNC_PBrainZ.lua")

        local Message = PsychopatzCore.Conversation.Message
        local Sync = PNC.ConversationMemorySync
        local Speech = PNC.NameplateSpeech
        local view = {
            spec = {
                npcID = "npc-one",
                characterUUID = "player-one",
                context = {
                    npcName = "Harley",
                    playerName = "Alex",
                    conversationLifecycleState = { token = "token-one" },
                },
            },
            session = {
                namespace = "Test",
                characterUUID = "player-one",
                currentNode = { choices = {} },
                append = function(self)
                    local message = Message.New({
                        messageID = "conversation-one:1",
                        saveUUID = Message.GetSaveID(),
                        conversationID = "conversation-one",
                        sequence = 1,
                        playerUUID = self.characterUUID,
                        npcUUID = "npc-one",
                        speakerID = "player-one",
                        speakerKind = "player",
                        text = "Hello",
                    })
                    Message.Publish(message)
                    return message
                end,
            },
            historyPart = {
                messages = {},
                setTyping = function() end,
            },
        }
        function view:isConversationInteractive() return true end
        PsychopatzCore.Conversation.instance = view

        local Integration = PNC.PBrainZ
        local longReply = string.rep("A", 5000)
        local submitted = Integration.Submit(view, "Hello")
        T.truthy(submitted, "LLM request submitted")
        local packet = Integration.Poll()
        T.equal(packet.status, "pending", "LLM request polled")
        T.equal(reservations[1].npcID, "npc-one",
            "LLM request reserves the authoritative NPC")
        T.equal(reservations[1].token, "token-one",
            "LLM request reservation carries the conversation token")
        T.equal(reservations[1].requestID, packet.request_id,
            "LLM request reservation binds the bridge request ID")
        T.truthy(traceEvents[1] and traceEvents[1].event == "llm.request_queued",
            "queued request was not published to the core trace")
        T.truthy(traceEvents[2] and traceEvents[2].event == "llm.request_polled",
            "polled request was not published to the core trace")

        -- The player closed the conversation before the provider returned.
        PsychopatzCore.Conversation.instance = nil
        local pendingRecord = Speech.Get("npc-one")
        T.truthy(pendingRecord and pendingRecord.pending,
            "closed UI does not expose pending nameplate state")
        T.equal(Speech.GetDisplayText(pendingRecord), ".",
            "pending nameplate does not use the shared typing frame")
        view.session = nil
        local delivered = Integration.Deliver({
            request_id = packet.request_id,
            response_text = longReply,
        })
        T.truthy(delivered.accepted, "closed UI still accepts provider response")
        T.equal(delivered.presentation, "nameplate", "closed UI selects nameplate presentation")
        T.equal(releases[1].requestID, packet.request_id,
            "completed closed-UI request releases its lease")
        local record = Speech.Get("npc-one")
        T.truthy(record, "detached response reaches nameplate")
        T.equal(record.message.text, longReply,
            "nameplate keeps canonical response text")
        T.truthy(traceEvents[3] and traceEvents[3].event == "llm.response_detached",
            "detached response was not published to the core trace")
        local batch = Sync.Poll()
        T.equal(batch.pendingCount, 2, "player and detached NPC messages are queued")
        T.equal(batch.messages[2].messageID, "llm-response:" .. packet.request_id,
            "detached response keeps provider correlation ID")

        -- The compact overlay uses a Core headless host but remains on the same
        -- submission, polling, persistence, and detached-delivery pipeline.
        local headlessView = {
            headless = true,
            pbrainz = true,
            spec = {
                npcID = "npc-two",
                characterUUID = "player-one",
                context = { npcName = "Harley", playerName = "Alex" },
            },
            session = {
                namespace = "Test",
                characterUUID = "player-one",
                conversationID = "conversation-two",
                currentNode = { choices = {} },
                append = function(self)
                    local message = Message.New({
                        messageID = "conversation-two:1",
                        saveUUID = Message.GetSaveID(),
                        conversationID = self.conversationID,
                        sequence = 1,
                        playerUUID = self.characterUUID,
                        npcUUID = "npc-two",
                        speakerID = "player-one",
                        speakerKind = "player",
                        text = "Hello from the overlay",
                    })
                    Message.Publish(message)
                    return message
                end,
            },
            historyPart = {
                messages = {},
                setTyping = function(self, speaker) self.typingSpeaker = speaker end,
            },
        }
        function headlessView:isConversationInteractive()
            return self.session.busy ~= true
        end

        local inlineSubmitted = Integration.Submit(headlessView, "Hello from the overlay")
        T.truthy(inlineSubmitted, "headless overlay request was rejected")
        local inlinePending = Speech.Get("npc-two")
        T.truthy(inlinePending and inlinePending.pending,
            "headless request did not expose pending nameplate state")
        local inlinePacket = Integration.Poll()
        local inlineDelivered = Integration.Deliver({
            request_id = inlinePacket.request_id,
            response_text = "Give me a moment.",
            provider_failure = true,
            semantic_tool_calls = {
                {
                    id = "reaction-1",
                    name = "social_react",
                    arguments = { kind = "praise", intensity = "normal" },
                },
                {
                    id = "identity-1",
                    name = "ask_name",
                    arguments = {},
                },
                {
                    id = "camp-1",
                    name = "order_camp",
                    arguments = { command_id = "camp" },
                },
            },
        })
        T.equal(inlineDelivered.presentation, "nameplate",
            "headless response did not detach to the nameplate")
        T.truthy(headlessView.session.llmSemanticResults
            and headlessView.session.llmSemanticResults[1]
            and headlessView.session.llmSemanticResults[1].accepted == true,
            "headless response did not execute the shared semantic tool pipeline")
        T.truthy(headlessView.session.llmSemanticResults[2]
            and headlessView.session.llmSemanticResults[2].accepted == true,
            "headless response did not execute the identity knowledge tool")
        T.equal(headlessView.session.llmSemanticResults[2].topicID,
            "identity_name",
            "identity tool selects the naming knowledge topic")
        T.truthy(headlessView.session.llmSemanticResults[2].responseText,
            "identity tool prepares the reciprocal identity prompt")
        T.equal(companionOrders[1].commandID, "camp",
            "camp LLM tool invokes the shared companion command")
        T.equal(companionOrders[1].npcID, "npc-two",
            "camp LLM tool targets the active NPC")
        T.equal(companionOrders[1].scope, "conversation",
            "camp LLM tool uses the conversation command scope")
        T.equal(companionOrders[1].callID, "camp-1",
            "camp LLM tool preserves its tool-call identity")
        T.equal(companionOrders[1].origin, "llm_tool",
            "camp LLM tool preserves its source")
        T.truthy(string.find(Speech.Get("npc-two").message.text, "name", 1, true),
            "headless identity tool preserves the reciprocal name prompt")
        T.equal(releases[2].requestID, inlinePacket.request_id,
            "completed headless request releases its lease")

        -- The closed overlay's nearby mode fans one player message out through the
        -- same serial poll/deliver pipeline, one request per recipient.
        local secondView = {
            headless = true,
            pbrainz = true,
            spec = {
                npcID = "npc-three",
                characterUUID = "player-one",
                context = { npcName = "Morgan", playerName = "Alex" },
            },
            session = {
                namespace = "Test",
                characterUUID = "player-one",
                conversationID = "conversation-three",
                currentNode = { choices = {} },
                append = function() return nil end,
            },
            historyPart = {
                messages = {},
                setTyping = function(self, speaker) self.typingSpeaker = speaker end,
            },
        }
        function secondView:isConversationInteractive()
            return self.session.busy ~= true
        end
        PNC.Conversation = PNC.Conversation or {}
        PNC.Conversation.InlineChat = PNC.Conversation.InlineChat or {}
        PNC.Conversation.InlineChat.State = {
            part = { inputMode = "nearby" },
            hosts = { headlessView, secondView },
        }
        local batchSubmitted = Integration.Submit(
            headlessView,
            "Hello everyone",
            PNC.Conversation.InlineChat.State.part
        )
        T.truthy(batchSubmitted, "nearby overlay request was rejected")
        local firstBatchPacket = Integration.Poll()
        T.equal(firstBatchPacket.request_id, Integration.GetPending().requestID,
            "nearby mode did not activate its first recipient")
        local firstBatchID = firstBatchPacket.request_id
        local firstBatchDelivered = Integration.Deliver({
            request_id = firstBatchID,
            response_text = "Hello from the first nearby NPC.",
        })
        T.truthy(firstBatchDelivered.accepted,
            "nearby mode did not deliver its first response")
        T.equal(Integration.GetPending().npcID, "npc-three",
            "nearby mode did not advance to its next recipient")
        local secondBatchPacket = Integration.Poll()
        local secondBatchDelivered = Integration.Deliver({
            request_id = secondBatchPacket.request_id,
            response_text = "Hello from the second nearby NPC.",
        })
        T.truthy(secondBatchDelivered.accepted,
            "nearby mode did not deliver its second response")
        T.equal(Integration.GetPending(), nil,
            "nearby mode left a request pending after all recipients replied")
        T.equal(releases[3].requestID, firstBatchID,
            "first nearby request releases its lease")
        T.equal(releases[4].requestID, secondBatchPacket.request_id,
            "second nearby request releases its lease")
        T.truthy(Speech.Get("npc-three"),
            "nearby mode did not expose the second NPC response")

        -- An authoritative social refusal animates the active close-up portrait, while
        -- the detached/nameplate paths above intentionally do not.
        socialReactionAccepted = false
        local activeMessages = {}
        local activeView = {
            headless = true,
            pbrainz = true,
            spec = {
                npcID = "npc-four",
                characterUUID = "player-one",
                context = {
                    npcName = "Harley",
                    playerName = "Alex",
                    conversationLifecycleState = { token = "token-four" },
                },
            },
            session = {
                namespace = "Test",
                characterUUID = "player-one",
                currentNode = { choices = {} },
                append = function() return nil end,
                queueMessage = function(_, speaker, payload, metadata)
                    activeMessages[#activeMessages + 1] = {
                        speaker = speaker,
                        payload = payload,
                        metadata = metadata,
                    }
                end,
            },
            historyPart = { setTyping = function() end },
        }
        function activeView:isConversationInteractive()
            return self.session.busy ~= true
        end
        PsychopatzCore.Conversation.instance = activeView
        local activeSubmitted = Integration.Submit(activeView, "Please greet me.")
        T.truthy(activeSubmitted, "active refusal request was not submitted")
        local activePacket = Integration.Poll()
        local activeDelivered = Integration.Deliver({
            request_id = activePacket.request_id,
            semantic_tool_calls = {
                {
                    id = "reaction-rejected",
                    name = "social_react",
                    arguments = { kind = "praise", intensity = "normal" },
                },
            },
        })
        T.truthy(activeDelivered.accepted, "active refusal response was not delivered")
        T.equal(activeMessages[1].metadata.portraitAnimation,
            "reaction.thumbsdown",
            "authoritative LLM refusal reaches the close-up portrait")
        T.equal(activeMessages[1].metadata.source.conversationToken,
            "token-four",
            "headless LLM response carries its conversation token to live presentation")

        -- A provider failure may arrive with legacy generic prose. An authoritative
        -- identity result must still replace that prose in the active conversation.
        activeView.session.busy = false
        local activeNameSubmitted = Integration.Submit(activeView, "What is your name?")
        T.truthy(activeNameSubmitted, "active identity request was not submitted")
        local activeNamePacket = Integration.Poll()
        local activeNameDelivered = Integration.Deliver({
            request_id = activeNamePacket.request_id,
            response_text = "Give me a moment.",
            provider_failure = true,
            semantic_tool_calls = {
                {
                    id = "identity-provider-failure",
                    name = "ask_name",
                    arguments = {},
                },
            },
        })
        T.truthy(activeNameDelivered.accepted,
            "active identity fallback response was not delivered")
        local askNameText = tostring(
            activeMessages[2].payload and activeMessages[2].payload.fallback or ""
        )
        T.falsy(string.find(askNameText, "Give me a moment.", 1, true),
            "provider fallback prose is replaced by the authoritative name prompt")
        T.truthy(askNameText ~= "" and (
            string.find(askNameText, "name", 1, true)
            or string.find(askNameText, "who you are", 1, true)
            or string.find(askNameText, "call you", 1, true)
            or string.find(askNameText, "speaking with", 1, true)
            or string.find(askNameText, "Introduce", 1, true)
        ), "provider fallback prose hid the reciprocal name prompt")
    end)

    T.test("map_actor_presentation", function()
        -- uses shared kernel T
        local FILE = T.path("ProjectHoomans", "client", "PNC/UI/Map/")
            .. "PNC_MapActorPresentation.lua"
        local PALETTE =
            T.path("ProjectHoomans", "client", "PNC/Presentation/")
            .. "PNC_NPCTypePalette.lua"

        local sourceID
        local sourceDefinition
        local decoratorID
        local decoratorDefinition
        local namesVisible = true

        PNC = {
            Const = {
                ORDER_FOLLOW = "follow",
            },
            TravelDirectory = {
                ListSupplementalActors = function()
                    return {
                        {
                            id = "core_actor",
                            actorID = "core_actor",
                            name = "Duplicate Core Actor",
                        },
                        {
                            id = "supplemental_actor",
                            name = "Supplemental Actor",
                            tacticalClass = "neutral",
                            role = "trader",
                            iconID = "supplemental_icon",
                            x = 30,
                            y = 40,
                        },
                    }
                end,
            },
            MapDisplay = {
                AreNamesVisible = function() return namesVisible end,
            },
            MapMarkerIcons = {
                Resolve = function(iconID)
                    if iconID ~= "supplemental_icon" then return nil end
                    return {
                        glyph = "X",
                        size = 10,
                        color = { r = 1, g = 0, b = 0, a = 1 },
                    }
                end,
            },
            NPCIdentityPresentation = {
                GetName = function(entry)
                    return entry and entry.name or "Unknown"
                end,
                GetKnownName = function(entry)
                    return entry and entry.name or nil
                end,
                IsNameKnown = function() return true end,
            },
        }

        local coreEntries = {
            {
                actorID = "core_actor",
                label = "Core Actor",
                provider = "DTLive",
                providerState = "materialized",
                position = { x = 10, y = 20, z = 0 },
            },
        }

        local CoreClient = {
            ListActors = function(raw)
                T.equal(raw, false,
                    "Hoomans queried the unspread canonical actor list incorrectly")
                return coreEntries
            end,
        }
        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
        ] = function()
            return CoreClient
        end

        local CoreActorMap = {
            RegisterSource = function(id, definition)
                sourceID = id
                sourceDefinition = definition
                return true
            end,
            RegisterDecorator = function(id, definition)
                decoratorID = id
                decoratorDefinition = definition
                return true
            end,
        }
        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldActorMap"
        ] = function()
            return CoreActorMap
        end

        T.load(PALETTE)
        package.preload["PNC/Presentation/PNC_NPCTypePalette"] =
            function() return PNC.NPCTypePalette end
        package.preload["PNC/Knowledge/PNC_NPCIdentityPresentation"] =
            function() return PNC.NPCIdentityPresentation end
        T.load(FILE)

        T.equal(sourceID, "ProjectHoomans:SupplementalActors",
            "Hoomans did not register the provider-neutral supplemental source")
        T.truthy(sourceDefinition and sourceDefinition.list,
            "supplemental source did not expose a list query")
        T.equal(decoratorID, "ProjectHoomans",
            "Hoomans did not register its Core presentation decorator")
        T.truthy(decoratorDefinition and decoratorDefinition.decorate,
            "Hoomans decorator did not expose a decorate function")
        local rows = sourceDefinition.list()
        T.equal(#rows, 1,
            "supplemental source reintroduced canonical Core actors")
        T.equal(rows[1].id, "supplemental_actor",
            "supplemental source returned the wrong actor")

        local supplementalStyle = decoratorDefinition.decorate(rows[1], {})
        T.equal(supplementalStyle.label, "Supplemental Actor [trader]",
            "Hoomans did not preserve the actor label convention")
        T.equal(supplementalStyle.color.r, 0.95,
            "supplemental actor did not use the shared neutral palette")
        T.equal(supplementalStyle.size, 9,
            "Hoomans actor marker did not use the Core marker size")
        T.truthy(supplementalStyle.showLabel,
            "Hoomans names-visible setting did not reach Core marker style")
        T.equal(supplementalStyle.icon.glyph, "X",
            "Hoomans marker icon was not translated into the Core style contract")

        local coreStyle = decoratorDefinition.decorate(coreEntries[1], {})
        T.equal(coreStyle.label, "Core Actor",
            "Hoomans decorator did not style canonical Core actors")

        local traderStyle = decoratorDefinition.decorate(rows[1], {
            label = "Dynamic Trader",
            hoverMetadata = { traderID = "trader:1" },
        })
        T.equal(traderStyle.label, "Dynamic Trader",
            "Hoomans decorator replaced DynamicTrading trader identity")

        namesVisible = false
        local hiddenStyle = decoratorDefinition.decorate(rows[1], {})
        T.falsy(hiddenStyle.showLabel,
            "Hoomans marker label remained visible after names were disabled")
    end)
end)

return T.finish("map_ui_debug.map_ui_debug_alpha")
