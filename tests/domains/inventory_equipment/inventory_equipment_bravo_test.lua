-- Consolidated ProjectHoomans domain test suite: inventory_equipment/inventory_equipment_bravo (17 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("inventory_equipment.inventory_equipment_bravo", function()
    T.test("inventory_ui", function()
        -- uses shared kernel T
        T.stubClientUI()

        local CLIENT_ROOT = T.path("ProjectHoomans", "client", "")
        local SHARED_ROOT = T.path("ProjectHoomans", "shared", "")

        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "common_lua" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "client" },
            { "PsychopatzCore", "shared" },
        })

        local WindowBase = {}
        function WindowBase:derive()
            local derived = {}
            setmetatable(derived, { __index = self })
            derived.__index = derived
            return derived
        end

        PsychopatzCore = {
            UI = {
                Window = WindowBase,
                Layout = {},
            },
        }
        T.load(T.path(
            "PsychopatzCore", "shared",
            "PsychopatzCore/Economy/PsychopatzCurrency.lua"
        ))

        local testNow = 1000
        PNC = {
            Core = {
                Now = function() return testNow end,
            },
            Network = {
                ClientState = {
                    characterPayloads = {},
                    snapshots = {},
                },
            },
            InventoryActions = {
                List = function() return {} end,
                IsAvailable = function() return false end,
            },
            Equipment = {
                CreateItem = function(fullType)
                    return {
                        getDisplayName = function() return fullType end,
                        getDisplayCategory = function() return "Item" end,
                        getTex = function() return "texture:" .. fullType end,
                        getActualWeight = function() return 1 end,
                    }
                end,
            },
        }

        getTexture = function(path) return path end
        package.preload["PNC/00_PNC_Init"] = function() return PNC end
        package.preload["ISUI/ISButton"] = function()
            ISButton = {}
            return ISButton
        end
        package.preload["PsychopatzCore/UI/PsychopatzUI"] = function()
            return PsychopatzCore.UI
        end

        T.load(CLIENT_ROOT .. "PNC/UI/Inventory/PNC_InventoryUI_Model.lua")
        T.load(CLIENT_ROOT .. "PNC/UI/Communities/PNC_ColonyStorageViewModel.lua")
        local tooltipModel = require
            "PsychopatzCore/UI/Inventory/PsychopatzInventoryTooltipModel"
        local profiles = require
            "PsychopatzCore/Inventory/PsychopatzItemTypeProfile"
        profiles.Register("Base.WaterBottle", {
            fluid = true, condition = true, conditionWhenDamaged = true,
        })
        T.truthy(tooltipModel ~= nil, "inventory tooltip model missing")
        local storageRows = PNC.ColonyStorageViewModel.BuildInventoryRows({ rows = {
            { recordIndex = 1, fullType = "Base.Crisps", name = "Crisps",
                quantity = 3, totalWeight = 0.6,
                tooltipState = { age = 1, hungChange = -0.2 } },
            { recordIndex = 2, fullType = "Base.Bandage", name = "Bandage",
                quantity = 2, totalWeight = 0.2 },
        } }, "", "name", {})
        T.equal(storageRows[1].groupHeader, true,
            "storage inventory category header missing")
        local storageCrispsRow
        for _, row in ipairs(storageRows) do
            if row.fullType == "Base.Crisps" then storageCrispsRow = row end
        end
        T.equal(storageCrispsRow.texture ~= nil, true,
            "storage inventory row texture missing")
        T.equal(storageCrispsRow.tooltipState.age, 1,
            "storage tooltip state was not projected to the row")

        local waterTooltip = tooltipModel.Build({
            source = "npc", id = "water_1", fullType = "Base.WaterBottle",
            name = "Plastic Bottle", category = "Water", weight = 1.1, stack = 1,
            conditionMax = 5,
            compactItem = {
                type = "Base.WaterBottle",
                cond = 3,
                uses = 0.5,
                itemState = {
                    fluidAmount = 1, fluidCapacity = 1,
                    fluidPrimaryType = "Water",
                    fluids = { { type = "Water", amount = 1 } },
                },
            },
        })
        T.truthy(string.find(waterTooltip.title, "Water", 1, true),
            "fluid tooltip does not include the primary liquid")
        local waterAmountLine
        for _, line in ipairs(waterTooltip.lines) do
            if line.label == "Amount" then waterAmountLine = line end
        end
        T.equal(waterAmountLine ~= nil, true, "fluid amount line missing")
        T.equal(waterAmountLine.value, "1.00 / 1.00",
            "fluid amount line does not preserve capacity")
        local waterConditionLine
        local waterRemainingLine
        for _, line in ipairs(waterTooltip.lines) do
            if line.label == "Condition" then waterConditionLine = line end
            if line.label == "Remaining" then waterRemainingLine = line end
        end
        T.equal(waterConditionLine.value, "3 / 5",
            "compact condition was not displayed")
        T.equal(waterRemainingLine, nil,
            "fluid tooltip should not display generic drainable remaining")

        local freshFood = tooltipModel.Build({
            source = "npc", id = "food_1", fullType = "Base.Crisps",
            name = "Crisps", category = "Food", weight = 0.2, stack = 1,
            compactItem = {
                type = "Base.Crisps",
                itemState = { age = 1, cooked = true, hungChange = -0.2 },
            },
        })
        T.truthy(string.find(freshFood.title, "Fresh", 1, true),
            "food tooltip status prefix missing")
        T.truthy(string.find(freshFood.title, "Cooked", 1, true),
            "food tooltip cooked prefix missing")
        local collapsedStorageRows = PNC.ColonyStorageViewModel.BuildInventoryRows({ rows = {
            { recordIndex = 1, fullType = "Base.Crisps", name = "Crisps",
                quantity = 3, totalWeight = 0.6 },
        } }, "", "name", { ["storage-category:item"] = true })
        T.equal(#collapsedStorageRows, 1,
            "collapsed storage category still exposed child rows")
        T.load(SHARED_ROOT .. "PNC/Conversation/PNC_ConversationGifts.lua")
        T.equal(PNC.Gifts.IsValidItemType("Base.Crisps"), true,
            "crisps are valid food gifts")
        local repeatedGiftEffect = PNC.Gifts.EvaluateEffect({
            "Base.Bandage", "Base.Bandage", "Base.Bandage", "Base.Bandage",
        })
        T.equal(repeatedGiftEffect.approval, 16,
            "repeated gifts are no longer reputation capped")
        T.equal(repeatedGiftEffect.familiarity, 2,
            "repeated gift familiarity remains cumulative")

        package.preload["PNC/UI/Inventory/PNC_InventoryUI_Model"] = function()
            return PNC.InventoryUIModel
        end
        package.preload["PsychopatzCore/UI/Inventory/PsychopatzInventoryList"] = function()
            ISPsychopatzInventoryList = {}
            return ISPsychopatzInventoryList
        end
        package.preload["PNC/UI/Inventory/PNC_InventoryUI_ContainerList"] = function()
            ISPNCInventoryContainerList = {}
            return ISPNCInventoryContainerList
        end
        package.preload["PNC/UI/Communities/PNC_ColonyStorageViewModel"] = function()
            return PNC.ColonyStorageViewModel
        end
        local quantityRequest
        package.preload["PNC/UI/Inventory/PNC_InventoryQuantityModal"] = function()
            PNC.InventoryQuantityModal = {
                Open = function(maximum, itemLabel, callbackTarget, callback)
                    quantityRequest = {
                        maximum = maximum,
                        itemLabel = itemLabel,
                        callbackTarget = callbackTarget,
                        callback = callback,
                    }
                    return quantityRequest
                end,
            }
            return PNC.InventoryQuantityModal
        end

        local contextPlayerID
        local context = { options = {} }
        function context:addOption(label, target, callback)
            self.options[#self.options + 1] = {
                label = label,
                target = target,
                callback = callback,
            }
        end

        ISContextMenu = {
            get = function(playerID)
                contextPlayerID = playerID
                return context
            end,
        }
        getMouseX = function() return 120 end
        getMouseY = function() return 240 end

        local function javaList(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
            }
        end

        local nestedContainer = {
            getItems = function() return javaList({}) end,
            getCapacityWeight = function() return 0 end,
            getEffectiveCapacity = function() return 18 end,
        }
        local playerBag = {
            getID = function() return 42 end,
            getFullType = function() return "Base.Bag_DuffelBag" end,
            getDisplayName = function() return "Duffel Bag" end,
            getItemContainer = function() return nestedContainer end,
            isFavorite = function() return true end,
            isEquipped = function() return true end,
        }
        local wornShirt = {
            getID = function() return 43 end,
            getFullType = function() return "Base.Shirt_Denim" end,
            getDisplayName = function() return "Denim Shirt" end,
            isFavorite = function() return false end,
            isEquipped = function() return false end,
        }
        local ammoOne = {
            getID = function() return 44 end,
            getFullType = function() return "Base.Bullets9mm" end,
            getDisplayName = function() return "9mm Round" end,
            isFavorite = function() return false end,
            isEquipped = function() return false end,
        }
        local ammoTwo = {
            getID = function() return 45 end,
            getFullType = function() return "Base.Bullets9mm" end,
            getDisplayName = function() return "9mm Round" end,
            isFavorite = function() return false end,
            isEquipped = function() return false end,
        }
        local rootContainer = {
            getItems = function()
                return javaList({ playerBag, wornShirt, ammoOne, ammoTwo })
            end,
            getCapacityWeight = function() return 4.5 end,
        }
        local player = {
            getInventory = function() return rootContainer end,
            getMaxWeight = function() return 12 end,
            getWornItems = function()
                return javaList({
                    { getItem = function() return wornShirt end },
                })
            end,
        }
        local playerContainers = PNC.InventoryUIModel.BuildPlayerContainers(player)
        T.equal(#playerContainers, 2, "player root and backpack selectors")
        T.equal(playerContainers[1].id, "root", "player root selector first")
        T.equal(playerContainers[2].label, "Duffel Bag", "player backpack selector")
        T.equal(PNC.InventoryUIModel.FindContainer(playerContainers, "missing"), nil,
            "missing container does not masquerade as root")
        local playerRows = PNC.InventoryUIModel.BuildPlayerRows(playerContainers[1], player)
        local playerRowsByID = {}
        for _, row in ipairs(playerRows) do playerRowsByID[row.id] = row end
        T.equal(playerRowsByID["42"].favorite, true, "player favorite row state")
        T.equal(playerRowsByID["42"].equipped, true, "player equipped row state")
        T.equal(playerRowsByID["43"].equipped, true,
            "player worn item protected even when InventoryItem:isEquipped is false")
        local giftRows = PNC.InventoryUIModel.BuildPlayerRows(
            playerContainers[1], player, nil, true
        )
        T.truthy(#giftRows > 0, "gift mode retains valid equipment gifts")
        T.truthy(#giftRows < #playerRows, "gift mode removes ordinary non-gifts")
        for _, row in ipairs(giftRows) do
            T.equal(row.giftValid, true, "gift mode filters invalid item rows")
        end
        local playerAmmoGroup
        for _, row in ipairs(playerRows) do
            if row.fullType == "Base.Bullets9mm" then playerAmmoGroup = row end
        end
        T.equal(playerAmmoGroup.groupHeader, true, "matching player items collapse")
        T.equal(playerAmmoGroup.stack, 2, "collapsed player quantity")
        local playerAmmoSelection = PNC.InventoryUIModel.BuildTransferSelection(
            playerAmmoGroup,
            1
        )
        T.equal(#playerAmmoSelection.itemIDs, 1, "partial player selection")
        local expandedPlayerRows = PNC.InventoryUIModel.BuildPlayerRows(
            playerContainers[1],
            player,
            { [playerAmmoGroup.groupKey] = true }
        )
        local expandedAmmoCount = 0
        for _, row in ipairs(expandedPlayerRows) do
            if row.fullType == "Base.Bullets9mm" then
                expandedAmmoCount = expandedAmmoCount + 1
            end
        end
        T.equal(expandedAmmoCount, 3, "expanded group has header and members")

        -- A player may carry literal money items rather than one compact record. The
        -- viewer must aggregate these during the native scan instead of allocating a
        -- full tooltip/protection row for every unit.
        local moneyItems = {}
        for index = 1, 10000 do
            local itemID = "money_" .. tostring(index)
            moneyItems[index] = {
                getID = function() return itemID end,
                getFullType = function() return "Base.Money" end,
                getDisplayName = function() return "Money" end,
                isFavorite = function() return false end,
                isEquipped = function() return false end,
            }
        end
        for index = 1, 3 do
            moneyItems[#moneyItems + 1] = {
                getID = function() return "bundle_" .. tostring(index) end,
                getFullType = function() return "Base.MoneyBundle" end,
                getDisplayName = function() return "Money Bundle" end,
                isFavorite = function() return false end,
                isEquipped = function() return false end,
            }
        end
        local largeMoneyContainer = {
            getItems = function() return javaList(moneyItems) end,
        }
        local largeMoneyPlayer = {
            getInventory = function() return largeMoneyContainer end,
            getWornItems = function() return javaList({}) end,
        }
        local largeMoneyRows = PNC.InventoryUIModel.BuildPlayerRows({
            id = "root", container = largeMoneyContainer,
        }, largeMoneyPlayer)
        T.equal(#largeMoneyRows, 1,
            "money and bundles collapse into one currency row")
        local largeMoneyRow = largeMoneyRows[1]
        T.truthy(largeMoneyRow ~= nil, "unified money row is visible")
        T.equal(largeMoneyRow.aggregate, true,
            "literal money row uses the aggregate display path")
        T.equal(largeMoneyRow.currency, true,
            "literal money row uses the currency display path")
        T.equal(largeMoneyRow.category, "Currency",
            "currency rows use the dedicated category")
        T.equal(largeMoneyRow.stack, 10300,
            "currency row displays total value")
        T.equal(largeMoneyRow.currencyUnits, 10300,
            "currency row preserves both physical values")
        T.equal(largeMoneyRow.currencyLoose, 10000,
            "currency row tracks loose money internally")
        T.equal(largeMoneyRow.currencyBundles, 3,
            "currency row tracks bundles internally")
        T.equal(largeMoneyRow.itemIDs, nil,
            "currency row does not retain one transfer ID per unit")
        local largeMoneySelection = PNC.InventoryUIModel.BuildTransferSelection(
            largeMoneyRow, 250
        )
        T.equal(largeMoneySelection.quantity, 250,
            "aggregate money selection preserves requested quantity")
        T.equal(largeMoneySelection.currencyAmount, 250,
            "currency selection preserves value rather than expanding IDs")
        T.equal(largeMoneySelection.currencyFullType, nil,
            "money selection uses value-based normalization")
        T.equal(#largeMoneySelection.itemIDs, 0,
            "currency selection does not expand physical IDs")
        local largeBundleSelection = PNC.InventoryUIModel.BuildTransferSelection(
            largeMoneyRow, 300
        )
        T.equal(largeBundleSelection.currencyAmount, 300,
            "currency selection uses requested value units")
        T.equal(largeBundleSelection.currencyFullType, nil,
            "bundle value selection remains type-agnostic")

        local countedBundle = {
            getID = function() return "counted_bundle" end,
            getFullType = function() return "Base.MoneyBundle" end,
            getCount = function() return 82 end,
            getDisplayName = function() return "Money Bundle" end,
            isFavorite = function() return false end,
            isEquipped = function() return false end,
        }
        local countedBundleRows = PNC.InventoryUIModel.BuildPlayerRows({
            id = "root",
            container = { getItems = function() return javaList({ countedBundle }) end },
        }, largeMoneyPlayer)
        T.equal(countedBundleRows[1].stack, 8200,
            "counted native stack displays its currency value")
        T.equal(countedBundleRows[1].currencyUnits, 8200,
            "counted native stack keeps its logical currency value")
        local countedBundleSelection = PNC.InventoryUIModel.BuildTransferSelection(
            countedBundleRows[1], 8200)
        T.equal(countedBundleSelection.currencyAmount, 8200,
            "counted native stack transfers its logical value")

        local npcContainers = PNC.InventoryUIModel.BuildNPCContainers({
            items = {
                npc_bag = {
                    id = "npc_bag",
                    type = "Base.Bag_DuffelBag",
                    customName = "Work Bag",
                    bagContainer = "bag_npc_bag",
                    fav = true,
                    wornSlot = "base:back",
                },
            },
            containers = {
                root = { items = {} },
                bag_npc_bag = { items = {}, maxWeight = 18 },
            },
        })
        T.equal(#npcContainers, 2, "NPC root and backpack selectors")
        T.equal(npcContainers[2].label, "Work Bag", "NPC backpack selector")
        local npcRows = PNC.InventoryUIModel.BuildNPCRows({
            items = {
                npc_bag = {
                    id = "npc_bag",
                    type = "Base.Bag_DuffelBag",
                    container = "root",
                    fav = true,
                    wornSlot = "base:back",
                },
                nails_a = {
                    id = "nails_a",
                    type = "Base.Nails",
                    container = "root",
                    stack = 2,
                },
                nails_b = {
                    id = "nails_b",
                    type = "Base.Nails",
                    container = "root",
                    stack = 3,
                },
                identity_card = {
                    id = "identity_card",
                    type = "Base.IDcard",
                    container = "root",
                },
            },
            containers = {
                root = {
                    items = { "npc_bag", "nails_a", "nails_b", "identity_card" },
                },
            },
        }, "root")
        local npcRowsByID = {}
        local npcNailsGroup
        for _, row in ipairs(npcRows) do
            npcRowsByID[row.id] = row
            if row.fullType == "Base.Nails" then npcNailsGroup = row end
        end
        T.equal(npcRowsByID["npc_bag"].favorite, true, "NPC favorite row state")
        T.equal(npcRowsByID["npc_bag"].equipped, true, "NPC equipped row state")
        T.equal(npcNailsGroup.stack, 5, "compact NPC stacks combine")
        local groupedNailsTooltip = tooltipModel.Build(npcNailsGroup)
        local groupedNailsAmount
        for _, line in ipairs(groupedNailsTooltip.lines) do
            if line.label == "Amount" then groupedNailsAmount = line end
        end
        T.equal(groupedNailsAmount.value, "5",
            "grouped NPC tooltip did not expose aggregate quantity")
        local npcNailsSelection = PNC.InventoryUIModel.BuildTransferSelection(
            npcNailsGroup,
            4
        )
        T.equal(#npcNailsSelection.itemIDs, 2, "quantity spans compact stacks")
        T.equal(npcRowsByID["identity_card"].restricted, true,
            "identity card remains off-limits without lock metadata")

        local stateSeparatedRows = PNC.InventoryUIModel.BuildNPCRows({
            items = {
                food_a = { id = "food_a", type = "Base.Crisps", container = "root",
                    itemState = { age = 1 } },
                food_b = { id = "food_b", type = "Base.Crisps", container = "root",
                    itemState = { age = 2 } },
            },
            containers = { root = { items = { "food_a", "food_b" } } },
        }, "root")
        T.equal(#stateSeparatedRows, 2,
            "stateful NPC food rows were incorrectly grouped")
        T.equal(stateSeparatedRows[1].groupHeader, nil,
            "stateful NPC food row became a misleading group header")

        local currencyNPCRows = PNC.InventoryUIModel.BuildNPCRows({
            items = {
                npc_money = {
                    id = "npc_money", type = "Base.Money", container = "root",
                    stack = 22,
                },
                npc_bundles = {
                    id = "npc_bundles", type = "Base.MoneyBundle",
                    container = "root", stack = 18,
                },
            },
            containers = {
                root = { items = { "npc_money", "npc_bundles" } },
            },
        }, "root")
        local currencyNPCMoney
        for _, row in ipairs(currencyNPCRows) do
            if row.currency == true then currencyNPCMoney = row end
        end
        T.truthy(currencyNPCMoney ~= nil, "NPC unified currency row is visible")
        T.equal(currencyNPCMoney.stack, 1822, "NPC currency value is visible")
        local currencyNPCBundleSelection = PNC.InventoryUIModel.BuildTransferSelection(
            currencyNPCMoney, 100
        )
        T.equal(currencyNPCBundleSelection.currencyAmount, 100,
            "NPC currency transfer uses value units")
        T.equal(currencyNPCBundleSelection.currencyFullType, nil,
            "NPC currency transfer is type-agnostic")

        T.load(T.path("ProjectHoomans", "client", "PNC/Knowledge/PNC_NPCIdentityPresentation.lua"))
        package.preload["PNC/Knowledge/PNC_NPCIdentityPresentation"] =
            function() return PNC.NPCIdentityPresentation end
        T.load(CLIENT_ROOT .. "PNC/UI/Inventory/PNC_InventoryTransferEndpoint.lua")
        package.preload["PNC/UI/Inventory/PNC_InventoryTransferEndpoint"] = function()
            return PNC.InventoryTransferEndpoint
        end

        local opacityState = {
            signature = "0.55:0.08:0.04",
            window = 0.55,
            surface = 0.63,
            detail = 0.59,
            registered = {},
        }
        local coreOptions = {}
        function coreOptions.GetOpacity() return opacityState.window end
        function coreOptions.GetContentOpacitySignature()
            return opacityState.signature
        end
        function coreOptions.GetContentOpacity(role)
            return role == "surface" and opacityState.surface or opacityState.detail
        end
        function coreOptions.ApplyOpacity(window, value)
            if not window then return value end
            window.backgroundColor = window.backgroundColor or {}
            window.backgroundColor.a = value
            window.opacity = value
            return value
        end
        coreOptions.ApplyWindowOpacity = coreOptions.ApplyOpacity
        function coreOptions.ApplySurfaceOpacity(window, role)
            if not window then return end
            window.backgroundColor = window.backgroundColor or {}
            window.backgroundColor.a = coreOptions.GetContentOpacity(role)
            window.opacityRole = role
            return window.backgroundColor.a
        end
        function coreOptions.RegisterTarget(id, window)
            coreOptions.registered[id] = window
            return true
        end
        function coreOptions.UnregisterTarget(id)
            coreOptions.registered[id] = nil
            return true
        end
        package.preload["PsychopatzCore/UI/PsychopatzCommandHubOptions"] = function()
            return coreOptions
        end
        T.load(CLIENT_ROOT .. "PNC/UI/Inventory/PNC_InventoryWindow.lua")

        local styledWindow = setmetatable({
            playerList = { backgroundColor = {} },
            npcList = { backgroundColor = {} },
            playerContainerList = { backgroundColor = {} },
            npcContainerList = { backgroundColor = {} },
        }, { __index = ISPNCInventoryWindow })
        T.equal(styledWindow:applyOpacityStyle(), true,
            "inventory opacity style did not apply on first pass")
        T.equal(styledWindow.backgroundColor, nil,
            "content styling unexpectedly changed the window background")
        T.equal(styledWindow.contentSurfaceOpacity, 0.63,
            "inventory surface opacity did not use shared settings")
        T.equal(styledWindow.contentDetailOpacity, 0.59,
            "inventory detail opacity did not use shared settings")
        T.equal(styledWindow.playerList.backgroundColor.a, 0.59,
            "inventory list did not receive shared detail opacity")
        T.equal(styledWindow.npcContainerList.opacityRole, "detail",
            "inventory container rail did not receive shared detail role")
        T.equal(styledWindow:applyOpacityStyle(), false,
            "inventory opacity style reapplied without a settings change")
        opacityState.signature = "0.42:0.12:0.07"
        opacityState.window = 0.42
        opacityState.surface = 0.54
        opacityState.detail = 0.49
        T.equal(styledWindow:applyOpacityStyle(), true,
            "inventory opacity style did not react to settings change")
        T.equal(styledWindow.playerList.backgroundColor.a, 0.49,
            "inventory list kept stale detail opacity after settings change")

        local refreshRequests = {}
        PNC.Client = {
            RequestCharacterPayload = function(npcID, forceFull)
                refreshRequests[#refreshRequests + 1] = {
                    npcID = npcID,
                    forceFull = forceFull,
                }
                return true
            end,
        }
        local npcEndpoint = PNC.InventoryTransferEndpoint.NPC("npc_1")
        T.equal(npcEndpoint:requestSnapshot(true), true,
            "NPC endpoint accepts an explicit full refresh")
        T.equal(refreshRequests[1].npcID, "npc_1",
            "NPC refresh targets the selected character")
        T.equal(refreshRequests[1].forceFull, true,
            "NPC refresh requests the authoritative full payload")

        local refreshButton = {
            setVisible = function(self, value) self.visible = value end,
            setEnable = function(self, value) self.enabled = value end,
            setTitle = function(self, value) self.title = value end,
        }
        local refreshWindow = setmetatable({
            npcId = "npc_1",
            transferEndpoint = npcEndpoint,
            refreshNPCButton = refreshButton,
        }, { __index = ISPNCInventoryWindow })
        function refreshWindow:refreshInventory(force)
            self.refreshForced = force
        end
        function refreshWindow:updateInventoryTooltip() end
        PNC.InventoryWindow.instance = refreshWindow
        T.equal(refreshWindow:onRefreshNPCInventory(), true,
            "inventory refresh button dispatches")
        T.equal(refreshWindow.inventoryRefreshPending, true,
            "inventory refresh remains pending until the payload arrives")
        T.equal(refreshWindow.refreshForced, true,
            "inventory refresh repaints the existing view without clearing it")
        T.equal(refreshWindow:onRefreshNPCInventory(), false,
            "inventory refresh button blocks duplicate in-flight requests")
        PNC.InventoryWindow.OnInventoryPayloadApplied(
            "npc_1", 8, "character_payload")
        T.equal(refreshWindow.inventoryRefreshPending, false,
            "inventory refresh completes on full payload application")
        T.equal(refreshButton.enabled, false,
            "inventory refresh observes its short cooldown")
        T.equal(#refreshRequests, 2,
            "duplicate refresh did not send another request")
        testNow = 1800
        refreshWindow:updateInventoryRefreshButton()
        T.equal(refreshButton.enabled, true,
            "inventory refresh re-enables after its short cooldown")
        PNC.InventoryWindow.instance = nil

        local storageEndpoint = PNC.InventoryTransferEndpoint.Storage("storage_a")
        refreshWindow.transferEndpoint = storageEndpoint
        refreshWindow.npcId = nil
        T.equal(refreshWindow:onRefreshNPCInventory(), false,
            "inventory refresh button ignores storage endpoints")
        PNC.Network.ClientState.colonyManagement = { storage = {
            storageId = "storage_a",
            inventoryRevision = 7,
            usedWeight = 4,
            capacity = 200,
            rows = {{
                recordIndex = 3,
                fullType = "Base.Nails",
                name = "Nails",
                quantity = 25,
                totalWeight = 0.25,
            }},
        } }
        T.equal(storageEndpoint:revision(), 7, "storage endpoint revision")
        T.equal(#storageEndpoint:rows(), 2,
            "storage endpoint reuses category inventory rows")
        local storageSelection = PNC.InventoryTransferEndpoint.SelectionForRow(
            storageEndpoint,
            storageEndpoint:rows()[2],
            10
        )
        T.equal(storageSelection.records[1].recordIndex, 3,
            "storage selection retains authoritative record index")
        T.equal(storageSelection.records[1].quantity, 10,
            "storage selection retains requested quantity")
        storageEndpoint.readOnly = true
        local sent, readOnlyReason = storageEndpoint:send(
            "to_target", { itemIDs = { "1" } }, "root")
        T.equal(sent, false, "read-only storage endpoint rejects transfer")
        T.equal(readOnlyReason, "read_only", "read-only transfer reason")

        local window = setmetatable({}, { __index = ISPNCInventoryWindow })
        local eligibleIDs = PNC.InventoryWindow.CollectBulkTransferIDs({
            items = {
                { item = { id = "ordinary" } },
                { item = { id = "favorite", favorite = true } },
                { item = { id = "equipped", equipped = true } },
                { item = { id = "locked", restricted = true } },
                { item = playerRowsByID["43"] },
            },
        })
        T.equal(PNC.InventoryWindow.HasBulkTransferItems({
            items = { { item = largeMoneyRows[1] } },
        }), true, "large aggregate row enables bulk transfer without expansion")
        T.equal(#eligibleIDs, 1, "bulk transfer protected-item filtering")
        T.equal(eligibleIDs[1], "ordinary", "bulk transfer eligible item")
        window:showItemContext("player", { id = "player_item_1" })
        T.equal(contextPlayerID, 0, "context menu receives numeric player ID")
        T.equal(#context.options, 1, "player transfer context option")

        window.npcID = "npc_1"
        window.selectedNPCContainer = "root"
        window.sendTransfer = function(self, direction, row, destination, quantity)
            self.lastTransfer = {
                direction = direction,
                row = row,
                destination = destination,
                quantity = quantity,
            }
        end
        window:requestTransfer("player_to_npc", playerAmmoGroup, nil)
        T.equal(quantityRequest.maximum, 2, "group transfer opens quantity modal")
        quantityRequest.callback(quantityRequest.callbackTarget, 1)
        T.equal(window.lastTransfer.quantity, 1, "modal quantity reaches transfer")
        T.equal(window.lastTransfer.direction, "player_to_npc",
            "modal preserves transfer direction")

        window.playerContainers = {
            { id = "root" },
            { id = "bag_1" },
        }
        window.selectedPlayerContainer = "root"
        window.refreshInventory = function(self, force)
            self.refreshForced = force
        end
        T.equal(window:selectContainer("player", "bag_1"), true, "select player bag")
        T.equal(window.selectedPlayerContainer, "bag_1", "selected player bag retained")
        T.equal(window.refreshForced, true, "container selection refresh")
        window:cycleContainer("player", 1)
        T.equal(window.selectedPlayerContainer, "root", "container wheel cycles forward")
        window:cycleContainer("player", -1)
        T.equal(window.selectedPlayerContainer, "bag_1", "container wheel cycles backward")

        local listAppearanceSource = T.read(
            "PsychopatzCore", "client",
            "PsychopatzCore/UI/Inventory/PsychopatzInventoryList.lua"
        )
        local listLifecycleSource = T.read(
            "PsychopatzCore", "client",
            "PsychopatzCore/UI/Inventory/List/_Lifecycle.lua"
        )
        T.truthy(string.find(listLifecycleSource, "media/ui/icon.png", 1, true),
            "vanilla equipped circle texture missing")
        T.truthy(string.find(
            listLifecycleSource, "media/ui/inventoryPanes/FavouriteYes.png", 1, true
        ),
            "vanilla favorite star texture missing")
        T.truthy(string.find(
            listLifecycleSource,
            "media/ui/inventoryPanes/Button_TreeCollapsed.png",
            1,
            true
        ), "vanilla collapsed-group texture missing")
        T.truthy(string.find(listAppearanceSource, "row.restricted", 1, true),
            "off-limits row dimming missing")
        T.truthy(string.find(listLifecycleSource, "setContentOpacity", 1, true),
            "inventory item list has no shared content-opacity hook")
        local windowLayoutSource = T.read(
            "ProjectHoomans", "client",
            "PNC/UI/Inventory/InventoryWindow/_Layout.lua"
        )
        local windowLifecycleSource = T.read(
            "ProjectHoomans", "client",
            "PNC/UI/Inventory/InventoryWindow/_Lifecycle.lua"
        )
        T.truthy(string.find(windowLifecycleSource, "RegisterTarget", 1, true),
            "inventory window is not registered for live opacity updates")
        T.truthy(string.find(windowLayoutSource, "GetContentOpacitySignature", 1, true),
            "inventory window does not track shared opacity changes")

        local originalBuildPlayerRows = PNC.InventoryUIModel.BuildPlayerRows
        local buildPlayerRowsCalls = 0
        PNC.InventoryUIModel.BuildPlayerRows = function(...)
            buildPlayerRowsCalls = buildPlayerRowsCalls + 1
            return originalBuildPlayerRows(...)
        end
        local originalPlayerBagFavorite = playerBag.isFavorite
        local playerBagFavorite = true
        playerBag.isFavorite = function() return playerBagFavorite end
        local function refreshList()
            return {
                items = {},
                clear = function(self) self.items = {} end,
                addItem = function(self, label, item)
                    local row = { text = label, item = item }
                    self.items[#self.items + 1] = row
                    return row
                end,
            }
        end
        local refreshRevision = 1
        local originalGetSpecificPlayer = getSpecificPlayer
        getSpecificPlayer = function(index)
            T.equal(index, 0, "inventory refresh selects the local player")
            return player
        end
        local refreshEndpoint = {
            kind = "local_draft",
            id = "draft_1",
            displayName = "Draft NPC",
            revision = function() return refreshRevision end,
            containers = function() return { { id = "root", label = "Inventory" } } end,
            rows = function() return {} end,
        }
        local originalPlayerGetInventory = player.getInventory
        local refreshWindow = setmetatable({
            npcId = "npc_1",
            transferEndpoint = refreshEndpoint,
            selectedNPCContainer = "root",
            selectedPlayerContainer = "root",
            playerContainers = playerContainers,
            expandedPlayerGroups = {},
            playerList = refreshList(),
            npcList = refreshList(),
            playerContainerList = refreshList(),
            npcContainerList = refreshList(),
            contextSignature = nil,
            inventory = function() return {} end,
            updateInventoryRefreshButton = function() end,
            payload = function() return { snapshot = { id = "npc_1" } } end,
            setTitle = function(self, value) self.title = value end,
        }, { __index = ISPNCInventoryWindow })
        ISPNCInventoryWindow.refreshInventory(refreshWindow, false)
        T.equal(buildPlayerRowsCalls, 1,
            "stable player container rows were rebuilt after the refresh signature")
        playerBagFavorite = false
        PNC.InventoryWindow.instance = refreshWindow
        PNC.InventoryWindow.InvalidatePlayerRows()
        ISPNCInventoryWindow.refreshInventory(refreshWindow, false)
        T.equal(buildPlayerRowsCalls, 2,
            "favorite state changes rebuild rows after inventory invalidation")
        local refreshedBagRow
        for _, entry in ipairs(refreshWindow.playerList.items) do
            if entry.item.id == "42" then refreshedBagRow = entry.item end
        end
        T.equal(refreshedBagRow.favorite, false,
            "favorite state change was not rendered from the current row snapshot")
        refreshRevision = 2
        ISPNCInventoryWindow.refreshInventory(refreshWindow, false)
        T.equal(buildPlayerRowsCalls, 2,
            "NPC inventory revision rebuilt the unrelated player inventory rows")
        local replacementRootItems = { wornShirt }
        local replacementRoot = {
            getItems = function() return javaList(replacementRootItems) end,
            getCapacityWeight = function() return 2 end,
        }
        player.getInventory = function() return replacementRoot end
        ISPNCInventoryWindow.refreshInventory(refreshWindow, true)
        T.equal(buildPlayerRowsCalls, 4,
            "refresh rebuilt rows when the selected native container changed")
        T.equal(refreshWindow.playerList.items[1].item.id, "43",
            "refresh rendered rows from the replacement native container")
        player.getInventory = originalPlayerGetInventory
        playerBag.isFavorite = originalPlayerBagFavorite
        getSpecificPlayer = originalGetSpecificPlayer
        PNC.InventoryUIModel.BuildPlayerRows = originalBuildPlayerRows

        local modalSource = T.read(
            "ProjectHoomans", "client", "PNC/UI/Inventory/PNC_InventoryQuantityModal.lua"
        )
        T.truthy(string.find(modalSource, "GetContentOpacitySignature", 1, true),
            "quantity modal does not track shared opacity changes")
        T.truthy(string.find(
            modalSource,
            'require "RadioCom/ISUIRadio/ISSliderPanel"',
            1,
            true
        ), "quantity modal slider missing")
    end)

    T.test("inventory_wardrobe_compatibility", function()
        -- uses shared kernel T
        T.addPackagePaths()
        PNC = { Identity = {} }
        require 'PNC/Core/Identity/PNC_Identity_Appearance'
        local locations = { Beanie = 'Hat', HoodUp = 'SweaterHat', HoodDown = 'Sweater', Pants = 'Pants' }
        PNC.Equipment = { CreateItem = function(id) return { getBodyLocation = function() return locations[id] end } end }
        -- Installed BodyLocations declares SweaterHat exclusive with Hat and Sweater.
        PNC.Identity.Appearance.AreExclusive = function(a, b)
            return a == 'SweaterHat' and (b == 'Hat' or b == 'Sweater') or b == 'SweaterHat' and (a == 'Hat' or a == 'Sweater')
        end
        local Prepared = require 'PNC/Core/Inventory/PNC_Inventory/PNC_Inventory_AppearanceItems'
        local invalid = { appearance = { outfitItems = { 'Beanie', 'HoodUp', 'Pants' } } }
        local wardrobe = Prepared.Build(invalid)
        T.equal(#wardrobe, 3, 'exclusive generated garments all remain inventory items')
        T.equal(wardrobe[1].type, 'Beanie', 'the displaced hat remains in the outfit inventory')
        T.equal(wardrobe[1].wornSlot, nil, 'the displaced hat is loose')
        T.equal(wardrobe[2].wornSlot, 'SweaterHat', 'the later hood wins the native slot')
        T.equal(wardrobe[3].legacyIndex, 3, 'conflicts preserve source identity for unaffected garments')
        T.equal(#invalid.appearance.outfitItems, 3, 'compatibility projection does not mutate its source profile')
        wardrobe = Prepared.Build({ appearance = { outfitItems = { 'HoodUp', 'Beanie', 'Pants' } } })
        T.equal(wardrobe[1].wornSlot, nil, 'the reverse order leaves the hood loose')
        T.equal(wardrobe[2].wornSlot, 'Hat', 'the reverse order wears the hat')
        T.truthy(PNC.Identity.Appearance.WornSlotsConflict('base:hat', 'Hat'),
            'built-in slot aliases resolve to the same location')
        T.falsy(PNC.Identity.Appearance.WornSlotsConflict('mod:hat', 'Hat'),
            'modded locations keep distinct namespaces')
        wardrobe = Prepared.Build({ appearance = { outfitItemSpecs = {
            { type = 'Beanie' }, { type = 'HoodDown', itemState = { visualTextureChoice = 6 } }, { type = 'Pants' },
        } } })
        T.equal(#wardrobe, 3, 'hood-down layers correctly with the beanie')
        T.equal(wardrobe[2].itemState.visualTextureChoice, 6, 'compatibility projection preserves exact authored visuals')
        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/Definitions/Archetypes")
        local Actors = require 'PsychopatzCore/Actors/PsychopatzActors'
        local variant = Actors.Archetypes:Get('general').appearance.variants.male[2]
        T.equal(variant[2], 'Base.HoodieDOWN_WhiteTINT', 'the reported starter outfit no longer pairs a beanie with hood-up clothing')
    end)

    T.test("item_utility_hydration", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function number(value, fallback)
            local converted = tonumber(value)
            if converted ~= nil then return converted end
            return tonumber(fallback)
        end

        PNC = {
            Inventory = {
                ResolveItemState = function(item)
                    return item.itemState or {}
                end,
                DescribeLiquidContainer = function(item)
                    if item.id == "near_empty" then
                        return {
                            amount = 0.02,
                            capacity = 1,
                            primaryType = "Water",
                            safeWater = true,
                            canFill = true,
                            canDrink = true,
                            state = item.itemState,
                        }
                    end
                    return {
                        amount = 0,
                        capacity = 1,
                        primaryType = nil,
                        safeWater = true,
                        canFill = true,
                        canDrink = false,
                        state = item.itemState,
                    }
                end,
            },
            ItemUtility = {
                Internal = {
                    CoreInventory = {
                        getItemTypeId = function() return 101 end,
                    },
                    Constants = { TYPE_ID = 1, QUANTITY = 2 },
                    StateCodec = {},
                    Number = number,
                },
                GetStatic = function(typeID, fullType)
                    return {
                        typeId = typeID,
                        fullType = fullType,
                        hunger = 0,
                        thirst = 0,
                        negativeThirst = 0,
                        calories = 0,
                        hydrationYieldPerLiter = 0.50,
                        fluidHydration = false,
                        fluidContainer = false,
                        hydration = false,
                        food = false,
                        bandage = false,
                        unsafe = false,
                        burnt = false,
                        useDelta = 0,
                        maxUsedDelta = 1,
                    }
                end,
            },
        }

        T.load("ProjectHoomans", "server",
            "PNC/Supply/ItemUtility/PNC_ItemUtility_Descriptors.lua")

        local Utility = PNC.ItemUtility
        local request = {
            resourceKind = "HYDRATION",
            required = { thirst = 0.01 },
        }

        local nearEmpty = {
            id = "near_empty",
            type = "Base.WaterBottle",
            stack = 1,
            itemState = { fluidAmount = 0.02, fluidCapacity = 1,
                fluidPrimaryType = "Water" },
        }
        local descriptor = Utility.DescribeNPCItem(nearEmpty)
        T.truthy(descriptor, "near-empty bottle receives a descriptor")
        T.truthy(descriptor.fluidHydration,
            "canonical liquid state marks a bottle as a hydration item")
        T.truthy(descriptor.hydration,
            "a safe near-empty bottle remains drinkable")
        T.near(descriptor.fluidAmount, 0.02, 0.000001,
            "canonical liquid amount overrides stale static state")
        T.near(descriptor.thirst, 0.01, 0.000001,
            "hydration yield uses the canonical live amount")
        T.truthy(Utility.Supports(descriptor, request),
            "consumption accepts the same near-empty bottle selected by planning")

        local empty = {
            id = "empty",
            type = "Base.WaterBottle",
            stack = 1,
            itemState = { fluidAmount = 0, fluidCapacity = 1 },
        }
        local emptyDescriptor = Utility.DescribeNPCItem(empty)
        T.falsy(emptyDescriptor.hydration,
            "empty bottle is not accepted as a drink")
        T.falsy(Utility.Supports(emptyDescriptor, request),
            "empty bottle is rejected so refill can be selected")
    end)

    T.test("item_visual_roundtrip", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local Transfer = T.load("PsychopatzCore", "server",
            "PsychopatzCore/Inventory/PsychopatzItemTransfer.lua")
        local equipmentPath = "PNC/Core/Equipment/PNC_Equipment_Slots/"
        T.load("ProjectHoomans", "shared", equipmentPath .. "VisualCapture.lua")
        T.load("ProjectHoomans", "shared", equipmentPath .. "VisualNormalization.lua")
        local Equipment = PNC.Equipment

        Color = { new = function(r, g, b) return { r = r, g = g, b = b } end }
        ImmutableColor = { new = function(r, g, b)
            return {
                getRedFloat = function() return r end,
                getGreenFloat = function() return g end,
                getBlueFloat = function() return b end,
            }
        end }

        local shirtType = "Mod.PrintedShirt"
        local function item(fullType)
            local visual = { hue = 0.2, textureChoice = -1 }
            function visual:getBaseTexture() return self.baseTexture end
            function visual:setBaseTexture(value) self.baseTexture = value end
            function visual:getTextureChoice() return self.textureChoice end
            function visual:setTextureChoice(value) self.textureChoice = value end
            function visual:getHue() return self.hue end
            function visual:setHue(value) self.hue = value end
            function visual:getDecal() return self.decal end
            function visual:setDecal(value) self.decal = value end
            function visual:setTint(value) self.tint = value end
            local native = { color = Color.new(1, 1, 1), visual = visual, custom = false }
            function native:getFullType() return fullType end
            function native:getClothingItem() return {} end
            function native:getVisual() return visual end
            function native:setColorRed(value) self.colorRed = value end
            function native:getColorRed() return self.colorRed end
            function native:setCustomColor(value) self.custom = value end
            function native:isCustomColor() return self.custom end
            function native:setColor(value) self.color = value end
            function native:getR() return self.color.r end
            function native:getG() return self.color.g end
            function native:getB() return self.color.b end
            function visual:getTint(clothing)
                if clothing and native.custom then
                    return ImmutableColor.new(native:getR(), native:getG(), native:getB())
                end
                return self.tint
            end
            return native
        end

        local authoringItem = { type = shirtType, itemState = { condition = 7 } }
        T.truthy(Equipment.StoreVisualStateInItemState(authoringItem, {
            fullType = shirtType, baseTexture = 0, textureChoice = 2,
            hue = -0.4, decal = "ModDecal", customColor = true,
            tint = { r = 0.8, g = 0.7, b = 0.6 }, color = { r = 0.1, g = 0.2, b = 0.3 },
        }))
        T.equal(authoringItem.itemState.condition, 7, "encoding preserves unrelated item state")
        local target = item(shirtType)
        Transfer.ApplyState(target, authoringItem.itemState)
        T.equal(target.visual.baseTexture, 0, "zero-based asset index is preserved")
        T.equal(target.visual.textureChoice, 2)
        T.equal(target.visual.hue, -0.4)
        T.equal(target.visual.decal, "ModDecal")
        T.equal(target.visual.tint:getGreenFloat(), 0.7)
        T.equal(target:getG(), 0.2, "engine color matches authoring RGB")
        local captured = Transfer.CaptureState(target)
        local state = Equipment.VisualStateFromItemState(captured, shirtType)
        T.equal(Equipment.Internal.VisualStateSignature(state),
            Equipment.Internal.VisualStateSignature(Equipment.CaptureItemVisualState(target, shirtType)),
            "transfer and authoring capture the same selected variant")
        T.equal(state.hue, -0.4, "selected hue survives transfer capture")
        T.equal(state.tint.g, 0.7, "transfer preserves tint separately from rendered RGB")

        local legacy = item(shirtType)
        legacy.custom = true
        Transfer.ApplyState(legacy, { visualTextureChoice = "0", visualColorR = 0.4, visualCustomColor = false })
        T.equal(legacy.visual.textureChoice, 0, "legacy string index is accepted")
        T.equal(legacy.visual.hue, 0.2, "legacy record keeps the native hue")
        T.equal(legacy.colorRed, 0.4, "legacy sparse color is applied")
        T.falsy(legacy.custom, "an explicit false clears custom color")
        T.equal(Transfer.CaptureState(legacy).visualCustomColor, false,
            "portable state preserves an explicit false")
        local different = item("Mod.OtherShirt")
        Transfer.ApplyState(different, authoringItem.itemState)
        T.equal(different.visual.hue, 0.2, "a variant cannot recolor a different full type")
        legacy.visual.hue = math.huge
        T.equal(Transfer.CaptureState(legacy).visualHue, nil, "uninitialized hue is omitted")
    end)

    T.test("live_body_heavy_held_items", function()
        --[[
            Heavy hand items on a managed shell.

            Vanilla's window climb calls dropHeavyItems(), whose multiplayer branch
            sends PlayerDropHeldItems for the climbing character. That packet casts to
            IsoPlayer, so a managed IsoZombie that climbs an open window throws a
            ClassCastException, spams the log and desyncs the shell's hand slot. The
            guard must therefore stow heavy hand items before vanilla reaches
            IsoZombie.tryThump(), while leaving weapons in hand and never losing an item
            that cannot be stored.
        ]]
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED = T.path("ProjectHoomans", "shared", "")
        local FILE = SHARED
            .. "PNC/Core/Pathing/PNC_LiveBodyControl/PNC_LiveBodyControl_State.lua"

        PNC = {
            Core = {
                Now = function() return 1000 end,
                LogInfo = function() end,
                LogWarn = function() end,
                LogDebug = function() end,
                IsAuthority = function() return true end,
            },
            Const = {},
        }
        ItemTag = { HEAVY_ITEM = "HEAVY_ITEM" }

        T.load(FILE)

        local LiveBodyControl = PNC.LiveBodyControl

        local function makeItem(spec)
            spec = spec or {}
            return {
                IsInventoryContainer = function()
                    return spec.container == true
                end,
                hasTag = function(_, tag)
                    return spec.heavyTag == true and tag == ItemTag.HEAVY_ITEM
                end,
                getType = function()
                    return spec.itemType or "Base.Axe"
                end,
            }
        end

        local function makeZombie(primary, secondary)
            local zombie = { primary = primary, secondary = secondary }
            zombie.getPrimaryHandItem = function(self) return self.primary end
            zombie.getSecondaryHandItem = function(self) return self.secondary end
            zombie.setPrimaryHandItem = function(self, value) self.primary = value end
            zombie.setSecondaryHandItem = function(self, value) self.secondary = value end
            return zombie
        end

        -- 1. A carried container is the common heavy case (bags restored on
        -- rematerialization): it must move to the inventory and leave the hand empty.
        local container = makeItem({ container = true })
        local zombie = makeZombie(container)
        T.truthy(LiveBodyControl.ClearHeavyHeldItems(zombie),
            "heavy container was not cleared")
        T.falsy(zombie.primary, "heavy container stayed in the hand")

        -- 2. Tagged heavy items are sheltered the same way.
        local tagged = makeItem({ heavyTag = true })
        zombie = makeZombie(nil, tagged)
        T.truthy(LiveBodyControl.ClearHeavyHeldItems(zombie),
            "tagged heavy item was not cleared")
        T.falsy(zombie.secondary, "tagged heavy item stayed in the hand")

        -- 3. Unwieldy engine types are sheltered by type name.
        zombie = makeZombie(makeItem({ itemType = "Generator" }))
        T.truthy(LiveBodyControl.ClearHeavyHeldItems(zombie),
            "generator was not cleared")

        -- 4. A weapon is not heavy: NPC visuals and animations must not change.
        local weapon = makeItem({ itemType = "Base.Axe" })
        zombie = makeZombie(weapon, nil)
        T.falsy(LiveBodyControl.ClearHeavyHeldItems(zombie),
            "ordinary weapon was treated as heavy")
        T.equal(zombie.primary, weapon, "weapon was removed from the hand")

        -- 5. Only the client-side hand slot changes: the item is never moved, so it
        -- cannot be lost or duplicated by this guard.
        zombie = makeZombie(container, container)
        T.truthy(LiveBodyControl.ClearHeavyHeldItems(zombie),
            "both hands were not cleared")
        T.falsy(zombie.primary, "primary heavy item stayed in hand")
        T.falsy(zombie.secondary, "secondary heavy item stayed in hand")

        -- 6. Native movement detection mirrors the movement test vanilla uses before
        -- it can reach tryThump(), so a climbable passage is blocked for a walking
        -- shell even when its action state is idle.
        local function movingZombie(nextX, nextY, x, y)
            return {
                getNextX = function() return nextX end,
                getNextY = function() return nextY end,
                getX = function() return x end,
                getY = function() return y end,
            }
        end
        T.truthy(LiveBodyControl.IsNativeMoving(movingZombie(1.2, 2, 1, 2)),
            "horizontal movement not detected")
        T.truthy(LiveBodyControl.IsNativeMoving(movingZombie(1, 2.3, 1, 2)),
            "vertical movement not detected")
        T.falsy(LiveBodyControl.IsNativeMoving(movingZombie(1, 2, 1, 2)),
            "idle body reported as moving")
        T.falsy(LiveBodyControl.IsNativeMoving({}), "missing movement API was not safe")
        T.falsy(LiveBodyControl.IsNativeMoving(nil), "nil body was not safe")

        -- 7. Climb-ahead guard: it must run for shells the managed-safety gate
        -- rejects (duplicates, lease mismatches) and must stay out of the server's
        -- authoritative hand slots, because the failing packet is client-only.
        local originalProbe = LiveBodyControl.GetVanillaPassageAhead
        LiveBodyControl.GetVanillaPassageAhead = function()
            return { id = "window" }, "window"
        end
        local heavyZombie = makeZombie(makeItem({ container = true }))
        isClient = function() return false end
        T.falsy(LiveBodyControl.ClearHeavyItemsForClimbAhead(heavyZombie),
            "server-side climb clear ran")
        T.truthy(heavyZombie.primary, "server-side climb clear touched the hand")
        isClient = function() return true end
        T.truthy(LiveBodyControl.ClearHeavyItemsForClimbAhead(heavyZombie),
            "client climb-ahead clear did not run")
        T.falsy(heavyZombie.primary, "client climb-ahead clear left the item")

        -- 8. Only climb-capable passages count: a door ahead is not a climb hazard.
        LiveBodyControl.GetVanillaPassageAhead = function()
            return { id = "door" }, "door"
        end
        local doorZombie = makeZombie(makeItem({ container = true }))
        T.falsy(LiveBodyControl.ClearHeavyItemsForClimbAhead(doorZombie),
            "door ahead triggered a climb clear")
        T.truthy(doorZombie.primary, "door ahead cleared the hand")

        -- 9. Window frames and thumpables are climb paths too.
        LiveBodyControl.GetVanillaPassageAhead = function()
            return { id = "frame" }, "window_frame"
        end
        local frameZombie = makeZombie(makeItem({ heavyTag = true }))
        T.truthy(LiveBodyControl.ClearHeavyItemsForClimbAhead(frameZombie),
            "window frame climb clear did not run")
        LiveBodyControl.GetVanillaPassageAhead = originalProbe

        -- 10. Hoppable low doors and fences are vaulted through the player-only
        -- ClimbOverFenceState, which dereferences BodyDamage an IsoZombie does not
        -- have. They must be recognised as a hazard and the vanilla lane stopped.
        local function door(hoppable, tall)
            return {
                isHoppable = function() return hoppable == true end,
                isTallHoppable = function() return tall == true end,
            }
        end
        T.truthy(LiveBodyControl.IsHoppableLowDoor(door(true, false)),
            "hoppable low door not detected")
        T.falsy(LiveBodyControl.IsHoppableLowDoor(door(true, true)),
            "tall hoppable door treated as vaultable")
        T.falsy(LiveBodyControl.IsHoppableLowDoor(door(false, false)),
            "non-hoppable door treated as vaultable")
        T.falsy(LiveBodyControl.IsHoppableLowDoor(nil), "nil door was not safe")
        T.falsy(LiveBodyControl.IsHoppableLowDoor({}), "door without API was not safe")

        -- 11. A moving shell facing a hoppable low door has its native lane stopped,
        -- which is what keeps vanilla out of that state. The crossing then belongs to
        -- the PNC action runtime.
        local behaviorsCanceled = 0
        local pathsCleared = 0
        local vaultZombie = {
            getNextX = function() return 2 end,
            getNextY = function() return 1 end,
            getX = function() return 1 end,
            getY = function() return 1 end,
            getModData = function() return {} end,
            getPathFindBehavior2 = function()
                return {
                    cancel = function() behaviorsCanceled = behaviorsCanceled + 1 end,
                    reset = function() end,
                }
            end,
            setPath2 = function() pathsCleared = pathsCleared + 1 end,
        }
        LiveBodyControl.GetVanillaPassageAhead = function()
            return door(true, false), "door"
        end
        isClient = function() return false end
        T.truthy(LiveBodyControl.BlockVanillaPassage(vaultZombie, nil, 1000),
            "hoppable low door did not stop the vanilla lane on the authority side")
        T.equal(pathsCleared, 1, "native path was not cleared at the vault hazard")
        T.equal(behaviorsCanceled, 1,
            "native pathfind behavior was not cancelled at the vault hazard")

        -- 12. An idle body is not touched: only a moving one can reach tryThump().
        vaultZombie.getNextX = function() return 1 end
        T.falsy(LiveBodyControl.BlockVanillaPassage(vaultZombie, nil, 2000),
            "idle body was stopped at a vault hazard")
        LiveBodyControl.GetVanillaPassageAhead = originalProbe

        -- 13. Missing surface must be safe.
        T.falsy(LiveBodyControl.ClearHeavyHeldItems(nil), "nil body was not safe")
        T.falsy(LiveBodyControl.ClearHeavyHeldItems({}), "empty body was not safe")
        T.falsy(LiveBodyControl.ClearHeavyHeldItems(makeZombie(nil)),
            "empty hands reported a change")
    end)

    T.test("npc_authoring_equipment_color", function()
        local F = require("tests/support/pnc_authoring_session")()
        local T, Model, copy = F.T, F.Model, F.copy

        -- Use the production visual codec, preview model and inventory projection;
        -- replace native item creation and template generation at their boundaries.
        T.load("ProjectHoomans", "shared", "PNC/Core/Equipment/PNC_Equipment_Slots/VisualNormalization.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Equipment/PNC_Equipment_Slots/VisualCapture.lua")
        PNC.Equipment.NormalizeLoadoutSpec = function(source)
            local result = copy(source or {})
            result.wornVisuals = result.wornVisuals or {}
            return result
        end
        PNC.Inventory.Internal = { normalizeLegacyBagSlot = function() end }
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Inventory/PNC_Inventory/Equipment/PNC_Inventory_EquipmentSync.lua")

        local creations, rebuilds = 0, 0
        PNC.Equipment.CreateItem = function()
            creations = creations + 1
            local shade = creations / 10
            local tint = {
                getRedFloat = function() return shade end,
                getGreenFloat = function() return .4 end,
                getBlueFloat = function() return .6 end,
            }
            local visual = {
                getTint = function() return tint end,
                getBaseTexture = function() return creations end,
                getTextureChoice = function() return 2 end,
                getDecal = function() return "BagDecal" end,
            }
            return { getVisual = function() return visual end,
                getClothingItem = function() return {} end }
        end
        local bagType, bagKey, explicitState = "Base.Bag_DuffelBag", "tmpl:bag:0", nil
        PNC.Inventory.CreateFromTemplate = function(record)
            rebuilds = rebuilds + 1
            local id = "bag:" .. rebuilds
            record.inventory = {
                items = { [id] = { id = id, type = bagType, templateKey = bagKey,
                    wornSlot = "Back", maxWeight = 20,
                    itemState = copy(explicitState or { condition = 8, modData = { kept = true } }) } },
                worn = { Back = id }, equipped = {}, attached = {}, containers = {},
            }
            PNC.Inventory.SyncEquipmentFromInventory(record)
            return record.inventory
        end
        PNC.Inventory.EnsureRecordInventory = PNC.Inventory.CreateFromTemplate
        PNC.UniqueNPCs.Resolve = function(def, options)
            local record = copy(def)
            record.identitySeed = options.identitySeed
            return record
        end
        PNC.Identity.RollAppearance = function() end
        PNC.Identity.BuildPortraitSummary = nil

        local draft = Model.FromDefinition({
            displayName = "Alex Survivor", isFemale = false, equipmentSpawnMode = "none",
            identity = { survivor = { forename = "Alex", surname = "Survivor" } },
            appearance = { outfit = { mode = "none" } },
        }, { previewSeed = 42 })
        local function bag()
            local inventory = draft.runtimeRecord.inventory
            return inventory.items[inventory.worn.Back]
        end
        local function portrait()
            return Model.BuildPortraitSpec(draft).equipment.wornVisuals.Back
        end
        local initial = portrait()
        T.near(initial.tint.r, .1, .0001, "first native bag tint captured")
        local firstID = bag().id

        draft.identity.survivor.forename = "Robin"
        draft.displayName = "Robin Survivor"
        T.near(portrait().tint.r, initial.tint.r, .0001, "name edit retains tint")
        draft.appearance.voice = { mode = "item", prefix = "James", type = 0, pitch = 30 }
        T.near(portrait().tint.r, initial.tint.r, .0001, "pitch edit retains tint")
        T.equal(creations, 1, "scalar edits do not create another native backpack")
        draft.identity.survivor.skinTexture = "MaleBody03"
        draft.identity.survivor.hairModel = "Short"
        T.near(portrait().tint.r, initial.tint.r, .0001, "skin/hair edits retain backpack tint")

        draft.startingItems = { { type = "Base.Money", stack = 10, key = "money" } }
        draft.authoredFields.startingItems = true
        local carriedID = bag().id
        T.near(portrait().tint.r, initial.tint.r, .0001, "carried-item edit preserves backpack color")
        T.truthy(bag().id ~= carriedID, "carried-item edit rebuilds the inventory")
        draft.startingItems = {}

        -- A different outfit policy rebuilds inventory, including the archetype bag.
        draft.appearance.outfit = { mode = "random" }
        local rebuilt = portrait()
        T.truthy(bag().id ~= firstID, "regression exercises a newly allocated inventory item")
        T.near(rebuilt.tint.r, initial.tint.r, .0001, "inventory rebuild preserves bag color")
        T.equal(rebuilt.baseTexture, initial.baseTexture, "texture survives rebuild")
        T.equal(rebuilt.decal, initial.decal, "decal survives rebuild")
        T.equal(creations, 1, "same logical backpack never rerolls native visual")
        T.equal(bag().itemState.condition, 8, "new inventory condition retained")
        T.truthy(bag().itemState.modData.kept, "visual restoration preserves nonvisual state")
        T.equal(#Model.BuildDefinition(draft).startingItems, 0,
            "preview continuity does not promote generated backpack to authored inventory")

        -- Body changes resolve another runtime record, keeping the same generation.
        draft.isFemale = true
        T.near(portrait().tint.r, initial.tint.r, .0001, "body rebuild preserves backpack tint")
        T.equal(creations, 1, "body change does not reroll bag")

        -- A deliberate replacement with its own captured visual must win.
        explicitState = { visualFullType = bagType, visualTintR = .9,
            visualTintG = .8, visualTintB = .7, visualTextureChoice = 6 }
        draft.appearance.outfit = { mode = "none" }
        T.near(portrait().tint.r, .9, .0001, "new explicit color is not overwritten")
        T.equal(portrait().textureChoice, 6, "new explicit texture wins")

        explicitState = nil
        bagType = "Base.Bag_Schoolbag"
        draft.appearance.outfit = { mode = "random" }
        T.near(portrait().tint.r, .2, .0001, "different backpack type gets its own visual")
        bagKey = "replacement:bag"
        draft.appearance.outfit = { mode = "none" }
        T.near(portrait().tint.r, .3, .0001, "different logical backpack does not inherit tint")

        -- Explicit generation changes are fresh looks, even if item type/key match.
        draft.previewSeed = 43
        Model.EnsureRuntimeRecord(draft, true)
        T.near(portrait().tint.r, .4, .0001, "new generation may roll a new backpack color")

        -- Reopening a fresh draft is independent of the previous preview.
        draft.runtimeRecord = nil
        T.near(portrait().tint.r, .5, .0001, "fresh preview has no stale visual cache")
    end)

    T.test("npc_authoring_item_preview", function()
        local F = require('tests/support/pnc_authoring_ui')()
        -- uses shared kernel T
        local function copy(v) if type(v) ~= 'table' then return v end; local out = {}; for k, child in pairs(v) do out[k] = copy(child) end; return out end
        PNC.NPCAuthoring = { Registry = { Copy = copy } }
        T.load('ProjectHoomans', 'shared', 'PNC/Core/Identity/PNC_Identity_Appearance.lua')
        T.load('ProjectHoomans', 'client', 'PNC/UI/NPCAuthoring/PNC_NPCAuthoringLoadout.lua')
        T.load('ProjectHoomans', 'client', 'PNC/UI/NPCAuthoring/PNC_NPCAuthoringCatalog.lua')
        local catalog, captures = PNC.NPCAuthoringCatalog, 0
        local script = { getNormalTexture = function() return nil end }
        catalog.Find = function(id) return { id = id, label = id, script = script } end
        catalog.Clothing = function() return { { id = 'Base.Necklace' } } end
        catalog.Create = function(id)
            captures = captures + 1
            return { fullType = id, tint = captures / 10 }
        end
        catalog.Items = function()
            return { { id = 'Base.Necklace', label = 'Necklace', script = script, search = 'necklace' } }
        end
        PNC.Equipment = { NormalizeLoadoutSpec = function(v) return v end }
        PNC.UniqueNPCAppearanceUI.Internal.locations = function() return { 'Neck' } end
        PNC.Inventory = { CaptureNativeItem = function(item) return { type = item.fullType, itemState = { visualTintR = item.tint } } end }
        F.Model.BuildBlueprint = function() return {} end
        F.Model.BuildPreviewDraft = copy
        F.Model.EnsureRuntimeRecord = function(draft) draft.runtimeRecord = {}; return draft.runtimeRecord end
        F.Model.BuildPortraitSpec = function(draft) return { key = tostring(draft.appearance.slots.Neck.itemState.visualTintR), appearance = copy(draft.appearance) } end
        local e = F.Class:new(0, 0, 1060, 700, { mode = 'companion', uiScale = 1 })
        e:initialise(); e:instantiate()
        e.draft = { displayName = 'Sam', identity = { survivor = {} }, appearance = { slots = {} }, startingItems = {} }
        function e:pullForm() return true end
        function e:refreshPreview() self:refreshLoadoutPage() end
        e.loadoutPart, e.loadoutViewRegion = 'neck', 'neck'
        local slot = { kind = 'worn', id = 'Neck', group = 'neck', label = 'Neck' }
        local original = e.draft
        local now = 1000
        getTimeInMillis = function() return now end
        e:openSlot(slot)
        local browser = e.itemExplorer
        browser.tiles[1].onclick(browser, browser.tiles[1])
        T.equal(browser.preview:getViewRegion(), 'neck', 'item viewer frames the region being edited')
        T.truthy(browser.preview.cameraTransition, 'the picker eases from body framing to the selected slot')
        now = now + 250
        local previousZoom = browser.preview.zoom
        browser.previewZoom[2].onclick(browser.preview)
        T.equal(browser.preview.zoom, previousZoom + 1, 'picker zoom uses the shared camera')
        T.truthy(browser.preview.cameraTransition, 'picker zoom is animated')
        T.equal(e.draft, original, 'item inspection never mutates the accepted draft')
        local tint = browser.preview.spec.appearance.slots.Neck.itemState.visualTintR
        browser.tiles[1].onclick(browser, browser.tiles[1])
        T.equal(captures, 1, 'reselecting an item does not roll another native tint')
        browser.tiles[1]:onMouseDoubleClick()
        T.equal(e.draft.appearance.slots.Neck.itemState.visualTintR, tint, 'double-click equips the exact appearance shown in the item viewer')
        T.equal(captures, 1, 'confirmation reuses the captured native choice')
        T.falsy(browser.visible, 'confirmed item preview is dismissed')
        local accepted = e.draft
        e:openSlot(slot); browser.tiles[1].onclick(browser, browser.tiles[1]); browser:Hide()
        T.equal(e.draft, accepted, 'Cancel preserves the previously accepted loadout')
        local held = { kind = 'held', id = 'secondary', group = 'held', label = 'Off hand' }
        local candidateSpec = { key = 'weapon-look', equipment = { secondaryFullType = 'Base.Hammer' } }
        local chosen
        function e:buildLoadoutCandidate(_, _, _, _, selection) chosen = selection; return {} end
        F.Model.BuildPortraitSpec = function() return candidateSpec end
        local baseline = { identity = { survivor = { hairModel = 'Pompadour' } },
            inventory = { items = { shirt = { type = 'Base.Shirt' } } } }
        e.previewDraft = { runtimeRecord = baseline }
        F.Model.EnsureRuntimeRecord = function(draft, force)
            T.equal(force, nil, 'gear preview uses the retained look path')
            T.equal(draft.runtimeRecord.identity.survivor.hairModel, 'Pompadour', 'face is kept for a try-on')
            draft.runtimeRecord.inventory.items.shirt.type = 'Base.OtherShirt'
            return draft.runtimeRecord
        end
        local inspect = e:loadoutPickerCallbacks(held, { ['Base.Hammer'] = true })
        local portrait = inspect({ id = 'Base.Hammer', label = 'Hammer' })
        T.equal(portrait.previewHandItems.secondary, chosen.native, 'selected weapon goes into the requested preview hand')
        T.equal(portrait.previewHandItems.primary, nil, 'off-hand selection does not replace the primary hand')
        T.equal(e.draft, accepted, 'in-hand rendering never mutates the accepted loadout')
        T.equal(baseline.inventory.items.shirt.type, 'Base.Shirt', 'try-on cannot change the baseline wardrobe')

        local selectedDesign, equippedDesign
        local variantOptions = {
            items = { { id = 'Base.Necklace', label = 'Necklace' } },
            initialID = 'Base.Necklace',
            variants = function()
                return { { field = 'textureChoice', key = 'UI_PNC_Authoring_Design', label = 'Design',
                    selected = selectedDesign and selectedDesign + 1 or 1, options = {
                        { value = 0, label = 'Plain' }, { value = 1, label = 'Striped' },
                    } } }
            end,
            preview = function() return { key = 'variant-look', design = selectedDesign } end,
            changeVariant = function(_, _, value) selectedDesign = value end,
            onChoose = function() equippedDesign = selectedDesign; return true end,
            beginVariantEdit = function()
                local previous = selectedDesign
                return function(accepted) if not accepted then selectedDesign = previous end end
            end,
        }
        browser:Show(variantOptions)
        T.truthy(browser.variantButton:getIsVisible(), 'Change is visible for the selected item')
        browser.variantButton.onclick(browser)
        local dialog = browser.variantDialog
        T.truthy(dialog.inUIManager, 'the completed card is mounted as a top-level window')
        T.truthy(dialog.alwaysOnTop, 'card opens in front of its browser')
        T.equal(dialog.parent, nil, 'no foreground overlay is attached to the browser')
        local variantList = dialog.list
        T.equal(#variantList.items, 3, 'group and variants are visible without opening a dropdown')
        variantList.onmousedown(browser, variantList.items[3].item)
        T.equal(dialog.portrait.spec.design, 1, 'design updates the dialog portrait live')
        T.equal(browser.preview.spec.design, nil, 'picker portrait keeps its previous design until Apply')
        T.falsy(browser:confirmSelection(), 'cannot equip while the design is staged')
        dialog.cancel.onclick(browser)
        T.equal(selectedDesign, nil, 'Cancel discards the staged variant')
        T.falsy(dialog.inUIManager, 'Cancel removes the window from input dispatch')
        browser.variantButton.onclick(browser)
        dialog = browser.variantDialog
        variantList = dialog.list
        variantList.onmousedown(browser, variantList.items[3].item)
        dialog.apply.onclick(browser)
        T.equal(selectedDesign, 1, 'Apply keeps the exact asset index')
        T.equal(equippedDesign, 1, 'Apply equips the staged design directly')
        T.falsy(browser:getIsVisible(), 'successful Apply returns to the editor')
        T.equal(browser.variantDialog, nil, 'applying closes the variant window')
        browser:Show(variantOptions)
        browser.variantButton.onclick(browser)
        dialog = browser.variantDialog
        browser:Hide()
        T.falsy(dialog.inUIManager, 'closing the browser removes its variant window')

        browser:Show({
            items = { { id = 'Base.Necklace', label = 'Necklace' } },
            initialID = 'Base.Necklace',
            variants = function() return {} end,
            changeVariant = function() error('fixed item cannot be changed') end,
        })
        T.falsy(browser.variantButton:getIsVisible(), 'fixed-design items hide Change')
        browser.variantButton.onclick(browser)
        T.equal(browser.variantDialog, nil, 'unsupported items cannot mount a dialog')

        local currentLook = { key = 'accepted-look' }
        browser:Show({
            items = { { id = 'Base.Necklace', label = 'Necklace' } },
            initialID = 'Base.Necklace',
            baselinePreview = currentLook,
            preview = function() return nil, nil, 1, 'Clear the other hand' end,
        })
        T.equal(browser.preview.spec, currentLook, 'incompatible try-on keeps the current NPC visible')
        T.equal(browser.hintText, 'Clear the other hand', 'picker shows the specific fit error')
        T.falsy(browser:confirmSelection(), 'fallback portrait does not allow an incompatible item')
        browser.selectedID = nil
        browser:refreshDetails()
        T.equal(browser.preview.spec, currentLook, 'no selected search result keeps the current NPC visible')
        T.equal(browser.preview:getViewRegion(), 'body', 'unselected equipment uses the full-body framing')
        T.equal(browser.preview.zoom, -3, 'unselected preview uses the neutral full-body zoom')
        local capturedState
        PNC.Equipment.VisualStateFromItemState = function(state) return { tint = { r = state.visualTintR } } end
        PNC.Equipment.StoreVisualStateInItemState = function(spec, state) spec.itemState.visualTintR = state.tint.r end
        PNC.Equipment.Internal = { applyItemVisualState = function(_, state) capturedState = state end }
        local _, _, _, _, stageVariant, beginVariant = e:loadoutPickerCallbacks({ kind = 'carry', id = 'new' })
        local item = { id = 'Base.Necklace' }
        local restore = beginVariant(item)
        local initialTint = captures / 10
        stageVariant(item, 'color', { r = .9, g = .8, b = .7 })
        T.equal(capturedState.tint.r, .9, 'stage applies visual state to the native try-on item')
        restore(false)
        T.equal(capturedState.tint.r, initialTint, 'cancel restores the exact native visual state')
        F.Model.BuildPortraitSpec = function()
            return { key = 'cached-look', equipment = {
                worn = { Neck = 'Base.Necklace' }, wornVisuals = { Neck = { tint = { r = .2 } } },
            } }
        end
        local inspectVariant, _, _, _, changeWornVariant, beginWornVariant =
            e:loadoutPickerCallbacks({ kind = 'worn', id = 'base:Neck' })
        local restoreWorn = beginWornVariant(item)
        changeWornVariant(item, 'color', { r = .9, g = .8, b = .7 })
        local latestPortrait = inspectVariant(item)
        T.equal(latestPortrait.equipment.wornVisuals.Neck.tint.r, .9,
            'portrait uses the staged visual over the cached wardrobe')
        T.equal(latestPortrait.equipment.worn['base:Neck'], nil, 'the canonical slot is not duplicated')
        restoreWorn(false)
        local cosmetics = require "PNC/UI/NPCAuthoring/PNC_NPCAuthoringCosmetics"
        local dressed = { key = 'face-with-gear', appearance = { outfit = 'Test Outfit' }, equipment = { worn = {
            ['base:Eyes'] = 'Base.Glasses', ['base:MaskFull'] = 'Base.Mask',
            ['base:MakeUp_Eyes'] = 'Base.MakeUp_Crow', ['base:MakeUp_Lips'] = 'Base.MakeUp_LipsRed',
        } } }
        browser:Show({
            items = { { id = 'Base.Necklace', label = 'Necklace' } },
            initialID = 'Base.Necklace',
            faceDetail = true,
            projectPreview = cosmetics.FacePreview,
            preview = function() return dressed end,
        })
        T.equal(browser.preview:getViewRegion(), 'head', 'makeup inspection focuses on the face')
        local face = browser.preview.spec.equipment.worn
        T.equal(face['base:Eyes'], nil, 'glasses do not cover makeup in the inspection portrait')
        T.equal(face['base:MaskFull'], nil, 'mask does not cover makeup in the inspection portrait')
        T.equal(face['base:MakeUp_Eyes'], 'Base.MakeUp_Crow', 'selected eye makeup remains on the portrait')
        T.equal(face['base:MakeUp_Lips'], 'Base.MakeUp_LipsRed', 'other makeup layers stay on the portrait')
        T.equal(dressed.equipment.worn['base:MaskFull'], 'Base.Mask', 'inspection never removes equipment from the draft')
        local loaded
        browser:Show({
            mode = 'preset',
            items = { { id = 'Base.Necklace', label = 'Preset' } },
            initialID = 'Base.Necklace',
            previewRequired = false,
            preview = function() return nil, nil, 1, 'portrait_unavailable' end,
            onChoose = function(entry) loaded = entry.id; return true end,
        })
        T.truthy(browser:confirmSelection(), 'a failed preset portrait never prevents loading')
        T.equal(loaded, 'Base.Necklace', 'Load reaches the preset action even without a portrait')
    end)

    T.test("npc_authoring_loadout", function()
        -- uses shared kernel T
        T.addPackagePaths()
        PNC = { Identity = {} }
        require "PNC/Core/Identity/PNC_Identity_Appearance"
        local Edits = require "PNC/UI/NPCAuthoring/PNC_NPCAuthoringLoadout"
        local draft = { appearance = { outfit = { mode = "none" }, slots = {} }, startingItems = {} }
        T.truthy(Edits.SetSlot(draft, { kind = "worn", id = "Shirt" },
            { type = "Base.Shirt", itemState = { visualTextureChoice = 3 } }), "clothing authors appearance")
        T.equal(draft.appearance.slots.Shirt.type, "Base.Shirt", "clothing slot remains canonical appearance")
        T.falsy(draft.authoringClears and draft.authoringClears.startingItems,
            "clothing alone does not clear unrelated inventory intent")
        T.truthy(Edits.SetSlot(draft, { kind = "worn", id = "Back" },
            { type = "Base.Bag", maxWeight = 20, wearableSlot = "Back" }), "bag selection")
        T.equal(#draft.startingItems, 1, "bag belongs to startingItems rather than cosmetic clothing")
        T.equal(draft.startingItems[1].wornSlot, "Back", "bag owns its wearable slot")
        T.equal(draft.startingItems[1].maxWeight, 20, "bag retains its container capacity")
        T.truthy(Edits.SetSlot(draft, { kind = "worn", id = "Back" }), "clear bag slot")
        T.equal(#draft.startingItems, 0, "clearing bag removes inventory representation too")
        T.equal(draft.appearance.slots.Back.mode, "none", "cleared bag cannot regenerate through appearance")
        local full = { appearance = { outfit = { mode = "item", id = "Police" } }, startingItems = {} }
        for i = 1, 128 do full.startingItems[i] = { type = "Base.Item", key = tostring(i) } end
        local before = full.appearance
        T.falsy(Edits.SetSlot(full, { kind = "worn", id = "Back" },
            { type = "Base.Bag", maxWeight = 20 }), "inventory limit rejects bag")
        T.equal(full.appearance, before, "rejection leaves original appearance object untouched")
        T.equal(full.appearance.outfit.id, "Police", "rejection cannot partially clear outfit")
        T.equal(#full.startingItems, 128, "rejection leaves inventory intact")
        local imported = { startingItems = { { type = "Base.Axe" }, { type = "Base.WaterBottle" } } }
        T.truthy(Edits.SetSlot(imported, { kind = "item", id = "item:2", index = 2 }), "imported keyless item can be removed")
        T.equal(#imported.startingItems, 1, "removal affects only selected keyless item")
        T.equal(imported.startingItems[1].type, "Base.Axe", "other imported items survive")
        local clothed = { appearance = { outfit = { mode = "random" }, slots = {} }, startingItems = {} }
        local baseline = { inventory = { items = {
            shirt = { type = "Base.Shirt", wornSlot = "Shirt", itemState = { visualTextureChoice = 4 } },
            pants = { type = "Base.Pants", wornSlot = "Pants", itemState = { visualColorR = 0.3 } },
        } } }
        T.truthy(Edits.SetSlot(clothed, { kind = "worn", id = "Shirt" }, { type = "Base.NewShirt" }, baseline), "single-slot replacement")
        T.equal(clothed.appearance.slots.Pants.type, "Base.Pants", "unrelated clothing stays equipped")
        T.equal(clothed.appearance.slots.Pants.itemState.visualColorR, 0.3, "unrelated exact item visual state is preserved")
        local dressed = 0
        local native = { type = "Base.NamedShirt", itemState = { visualTextureChoice = 7 } }
        PNC.Inventory = { CaptureNativeItem = function(item) return item end }
        SurvivorDesc = { new = function(register)
            T.equal(register, false, "preset capture uses an unregistered preview descriptor")
            local selected
            return {
                setFemale = function(_, female) T.equal(female, true, "preset capture applies selected gender") end,
                dressInNamedOutfit = function(_, id) selected = id; dressed = dressed + 1 end,
                getWornItems = function() return {
                    size = function() return selected == "ValidOutfit" and 1 or 0 end,
                    getItemByIndex = function() return native end,
                    getLocation = function() return setmetatable({}, { __tostring = function() return "base:shirt" end }) end,
                } end,
            }
        end }
        local captured = Edits.CaptureOutfit("ValidOutfit", true)
        T.equal(captured["base:shirt"].type, "Base.NamedShirt", "native preset becomes ordinary canonical slots")
        T.equal(captured["base:shirt"].itemState.visualTextureChoice, 7, "selected native visual choice is captured exactly")
        T.truthy(captured["base:shirt"].itemState ~= native.itemState, "captured visual state is detached")
        T.equal(dressed, 1, "one native preset capture per explicit choice")
        T.falsy(Edits.CaptureOutfit("MissingOutfit", true), "unavailable preset produces a normal rejection")
    end)

    T.test("npc_item_variants", function()
        -- uses shared kernel T
        T.addPackagePaths()
        PNC = { Equipment = { Internal = {
            NormalizeString = function(value) return value end,
        } } }
        require "PNC/Core/Equipment/PNC_Equipment_Slots/VisualNormalization"
        local variants = require "PNC/UI/NPCAuthoring/PNC_NPCAuthoringItemVariants"
        local applied
        PNC.Equipment.Internal.applyItemVisualState = function(_, state) applied = state end

        local function list(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
            }
        end

        local asset = {
            getBaseTextures = function() return list({ "mod/Plain" }) end,
            getTextureChoices = function() return list({ "mod/Striped", "mod/Checked" }) end,
            getAllowRandomTint = function() return true end,
        }
        local item = { getClothingItem = function() return asset end }
        local spec = { type = "MyMod.CheckedShirt" }
        local original = {
            fullType = spec.type, baseTexture = 0, textureChoice = 0, decal = "ModBadge",
            tint = { r = .2, g = .3, b = .4 },
        }
        PNC.Equipment.StoreVisualStateInItemState(spec, original)
        local groups = variants.Describe(item, original)
        T.equal(#groups, 2, "single base texture does not create a selector")
        T.equal(groups[1].options[2].label, "Checked", "designs come from the loaded mod asset")
        variants.Apply(item, spec, original, groups[1].field, groups[1].options[2].value)
        variants.Apply(item, spec, original, groups[2].field, groups[2].options[3].value)
        local saved = PNC.Equipment.VisualStateFromItemState(spec.itemState, spec.type)
        T.equal(saved.textureChoice, 1, "chosen design is persisted")
        T.equal(saved.decal, "ModBadge", "changing tint preserves the decal")
        T.equal(saved.customColor, true, "the engine gets an explicit color")
        T.equal(saved.color.r, applied.color.r, "preview and stored tint match")
        T.equal(variants.Describe(item, saved)[2].selected, 3, "saved palette color reopens selected")
        variants.Apply(item, spec, original, groups[2].field, false)
        T.equal(applied.tint.r, original.tint.r, "original asset tint can be restored")
        T.equal(applied.textureChoice, 1, "resetting tint preserves the new design")
        T.equal(#variants.Describe({}, {}), 0, "ordinary items never show clothing options")

        local draws = 0
        asset.getDecalGroup = function() return "ModPrints" end
        ItemVisual = { new = function()
            return {
                setDecal = function() end,
                getDecal = function(_, source)
                    T.equal(source, asset, "native decal sampling uses the selected asset")
                    draws = draws + 1
                    return draws % 2 == 0 and "ModBadge" or "AnotherPrint"
                end,
            }
        end }
        local decals = variants.Decals(item, original)
        T.equal(#decals, 2, "native decal draws are deduplicated")
        local prints = variants.Describe(item, original, decals)[2]
        T.equal(prints.field, "decal", "mod decal group enables a print selector")
        variants.Apply(item, spec, original, prints.field, prints.options[2].value)
        T.equal(applied.decal, "AnotherPrint", "selected print reaches native visual")

        asset.getAllowRandomHue = function() return true end
        local hue = variants.Describe(item, original, decals)[3]
        T.equal(hue.field, "hue", "assets that use hue variation expose it")
        variants.Apply(item, spec, original, hue.field, hue.options[2].value)
        saved = PNC.Equipment.VisualStateFromItemState(spec.itemState, spec.type)
        T.equal(saved.hue, applied.hue, "hue shift round-trips in stored native visual state")
    end)

    T.test("npc_presentation_held_item", function()
        -- uses shared kernel T
        local FILE = T.path(
            "ProjectHoomans",
            "client",
            "PNC/Debug/NPCPresentationDebug/PNC_NPCPresentationDebug_HeldItem.lua"
        )
        local ACTION_PROPS = T.path(
            "ProjectHoomans", "shared", "PNC/Core/Visuals/PNC_ActionProps.lua")
        local CLIENT_ACTION_PROPS = T.path(
            "ProjectHoomans", "client", "PNC/ActionProps/PNC_ClientActionProps.lua")

        local primary = { id = "original_primary" }
        local secondary = { id = "original_secondary" }
        local variables = {
            PNCPrimary = "Base.Knife",
            PNCSecondary = "Base.Bandage",
            PNCPrimaryType = "onehanded",
        }
        local created = {}
        local resetModels = 0

        PNC = {
            Equipment = {
                CreateItem = function(fullType)
                    if fullType ~= "Base.Apple"
                        and fullType ~= "Base.DoubleBarrelShotgun"
                        and fullType ~= "Base.CustomLauncher"
                    then
                        return nil, "invalid_full_type"
                    end
                    local item = {
                        fullType = fullType,
                        requiresBoth = fullType == "Base.DoubleBarrelShotgun",
                    }
                    function item:getFullType() return self.fullType end
                    function item:IsWeapon()
                        return self.fullType ~= "Base.Apple"
                    end
                    function item:getEatType()
                        return self.fullType == "Base.Apple" and "Food" or nil
                    end
                    function item:isRequiresEquippedBothHands()
                        return self.requiresBoth
                    end
                    created[#created + 1] = item
                    return item, "test_item"
                end,
            },
        }
        Events = nil
        require = nil

        local currentAction = nil
        local actionStack = {
            isEmpty = function() return currentAction == nil end,
            get = function(_, index)
                return index == 0 and currentAction or nil
            end,
            removeElement = function(_, action)
                if currentAction == action then currentAction = nil end
            end,
        }

        local function newJavaAction(owner)
            local action = {
                owner = owner,
                overrideHandModels = false,
                primary = nil,
                secondary = nil,
            }
            function action:setCustomRemoteTimedActionSync(value)
                self.customRemote = value
            end
            function action:setOverrideHandModelsObject(primaryItem, secondaryItem, reset)
                self.primary = primaryItem
                self.secondary = secondaryItem
                self.overrideHandModels = true
                if reset ~= false and owner.character.resetEquippedHandsModels then
                    owner.character:resetEquippedHandsModels()
                end
            end
            function action:getPrimaryHandItem() return self.primary end
            function action:getSecondaryHandItem() return self.secondary end
            function action:getMetaType() return "PNCActionPropHostAction" end
            function action:stopTimedActionAnim()
                self.stopTimedActionAnimCalled = true
                self.overrideHandModels = false
            end
            function action:forceStop() self.forceStopped = true end
            return action
        end

        ISBaseTimedAction = {
            derive = function(base, name)
                local class = { Type = name }
                setmetatable(class, { __index = base })
                return class
            end,
            new = function(self, character)
                local object = {
                    character = character,
                    maxTime = -1,
                }
                setmetatable(object, self)
                self.__index = self
                return object
            end,
            create = function(self)
                self.action = newJavaAction(self)
            end,
        }
        function ISBaseTimedAction:adjustMaxTime(value) return value end

        local body = {
            getModData = function() return { PNC_UUID = "held-npc" } end,
            getPrimaryHandItem = function() return primary end,
            getSecondaryHandItem = function() return secondary end,
            setPrimaryHandItem = function(_, item) primary = item end,
            setSecondaryHandItem = function(_, item) secondary = item end,
            getCharacterActions = function() return actionStack end,
            StartAction = function(_, action) currentAction = action end,
            getVariableString = function(_, name) return variables[name] or "" end,
            setVariable = function(_, name, value) variables[name] = value end,
            clearVariable = function(_, name) variables[name] = nil end,
            resetEquippedHandsModels = function() resetModels = resetModels + 1 end,
        }

        T.load(ACTION_PROPS)
        T.load(CLIENT_ACTION_PROPS)
        T.load(FILE)
        WeaponType = { FIREARM = 1, getWeaponType = function() return 1 end }
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Equipment/PNC_Equipment/PNC_Equipment_Hands.lua")

        local Holder = PNC.NPCPresentationHeldItem
        T.equal(Holder.DefaultItem(), "Base.DoubleBarrelShotgun",
            "held-item debugger defaults to the Project Hoomans shotgun")
        Holder.SetRequestedType("Base.Apple")
        local ok, reason = Holder.Toggle(body, "held-npc", 0)
        T.truthy(ok and reason == "temporary_action_prop",
            "arbitrary item action-prop toggle enabled: " .. tostring(reason))
        T.equal(primary.id, "original_primary",
            "action-prop mode preserves persistent primary hand")
        T.equal(secondary.id, "original_secondary",
            "action-prop mode preserves persistent secondary hand")
        local actionState = Holder.GetState(body, "held-npc")
        T.equal(actionState.mode, "action_prop", "non-weapon selected action-prop mode")
        T.equal(actionState.actionPrimary, nil,
            "food prop follows vanilla secondary-hand placement")
        T.equal(actionState.actionSecondary, "Base.Apple",
            "food prop was installed in the action secondary slot")
        T.truthy(actionState.actionOverride,
            "engine hand-model override is active")
        T.truthy(currentAction ~= nil, "debug action owns the character action slot")
        T.truthy(Holder.IsActive(body, "held-npc"), "held-item target is active")
        T.truthy(resetModels > 0, "action-prop model refresh was requested")

        ok, reason = Holder.Toggle(body, "held-npc", 0)
        T.falsy(ok, "second toggle disables held-item mode")
        T.equal(variables.PNCPrimary, "Base.Knife",
            "action-prop mode leaves primary descriptor unchanged")
        T.equal(variables.PNCSecondary, "Base.Bandage",
            "action-prop mode leaves secondary descriptor unchanged")
        T.equal(variables.PNCPrimaryType, "onehanded",
            "action-prop mode leaves primary type unchanged")
        T.equal(primary.id, "original_primary", "original primary item was restored")
        T.equal(secondary.id, "original_secondary", "original secondary item was restored")
        T.falsy(currentAction, "debug action was removed")
        T.falsy(Holder.IsActive(body, "held-npc"), "held-item mode is inactive")

        local unrelatedAction = {}
        currentAction = unrelatedAction
        Holder.SetRequestedType("Base.Apple")
        ok, reason = Holder.Enable(body, "held-npc", 0)
        T.falsy(ok, "action-prop mode does not replace an unrelated action")
        T.equal(reason, "npc_busy_action", "busy action reason is explicit")
        T.equal(currentAction, unrelatedAction, "unrelated action remains current")
        currentAction = nil

        Holder.SetHand("primary")
        ok, reason = Holder.Enable(body, "held-npc", 0)
        T.truthy(ok, "explicit primary action-prop placement enabled")
        actionState = Holder.GetState(body, "held-npc")
        T.equal(actionState.actionPrimary, "Base.Apple",
            "explicit primary placement reaches the action primary slot")
        T.equal(actionState.actionSecondary, nil,
            "explicit primary placement clears the action secondary slot")
        T.truthy(currentAction.customRemote,
            "debug action is marked local-only for remote timed-action sync")
        Holder.Disable("primary_prop_test_done")
        Holder.SetHand("auto")

        Holder.SetMode("action_prop")
        Holder.SetRequestedType(Holder.DefaultItem())
        ok, reason = Holder.Enable(body, "held-npc", 0)
        T.truthy(ok, "explicit action-prop mode accepts a weapon visual")
        actionState = Holder.GetState(body, "held-npc")
        T.equal(actionState.mode, "action_prop", "explicit action-prop mode is reported")
        T.equal(actionState.actionPrimary, Holder.DefaultItem(),
            "two-handed prop occupies action primary")
        T.equal(actionState.actionSecondary, Holder.DefaultItem(),
            "two-handed prop occupies action secondary")
        T.equal(primary.id, "original_primary",
            "action-prop weapon visual does not mutate persistent primary")
        Holder.Disable("weapon_prop_test_done")
        Holder.SetMode("auto")

        Holder.SetRequestedType(Holder.DefaultItem())
        ok, reason = Holder.Enable(body, "held-npc", 0)
        T.truthy(ok and reason == "temporary_item_equipped",
            "default shotgun can be equipped")
        T.equal(primary.fullType, "Base.DoubleBarrelShotgun",
            "default shotgun is in the primary hand")
        T.equal(secondary.fullType, "Base.DoubleBarrelShotgun",
            "default shotgun occupies both hands")
        Holder.Disable("shotgun_test_done")

        -- Characterize the established debug selector independently of combat's
        -- classifier: an opaque type uses the one-handed presentation fallback.
        Holder.SetMode("equipment")
        Holder.SetRequestedType("Base.CustomLauncher")
        ok, reason = Holder.Enable(body, "held-npc", 0)
        T.truthy(ok, "opaque debug item can be equipped")
        T.equal(PNC.Equipment.Internal.resolvePrimaryType(primary), "rifle",
            "combat classifier recognizes native firearm category")
        T.equal(Holder.GetState(body, "held-npc").primaryType, "onehanded",
            "debug selector retains its established opaque-item fallback")
        Holder.Disable("opaque_item_test_done")

        Holder.SetRequestedType("Base.NotAnItem")
        ok, reason = Holder.Enable(body, "held-npc", 0)
        T.falsy(ok, "invalid full type is rejected")
        T.equal(reason, "invalid_full_type", "invalid item reason is reported")
        T.equal(primary.id, "original_primary", "invalid item does not alter hands")
    end)

    T.test("provision_audit_backoff", function()
        -- uses shared kernel T
        local record = {
            id = "npc_backoff",
            alive = true,
            affiliation = { factionID = "colonists" },
            runtime = {},
        }

        PNC = {
            Core = { Now = function() return 12000 end },
            Registry = {
                Data = { [record.id] = record },
                Get = function(id)
                    if tostring(id) == record.id then return record end
                    return nil
                end,
            },
            ProvisionRuleRegistry = {
                Get = function(id)
                    if id == "food" then return { id = id } end
                    return nil
                end,
                List = function() return { { id = "food" } } end,
            },
            ProvisionEvaluator = {},
            SupplyMetrics = {
                Set = function() end,
                Increment = function() end,
            },
        }

        T.load(
            "ProjectHoomans",
            "server",
            "PNC/Provision/PNC_ProvisionScheduler.lua"
        )

        T.truthy(
            PNC.ProvisionScheduler.MarkDirty(record, "food", 5),
            "initial deferred provision rule"
        )
        PNC.ProvisionScheduler.LastAuditAt = 1
        PNC.ProvisionScheduler.Audit(12000)
        T.equal(
            PNC.ProvisionScheduler.Queue[1].readyAt,
            5,
            "periodic audit erased supply retry deadline"
        )

        PNC.ProvisionScheduler.MarkDirty(record, "food", 0)
        T.equal(
            PNC.ProvisionScheduler.Queue[1].readyAt,
            0,
            "explicit dirty event did not wake deferred provision rule"
        )
    end)

    T.test("provision", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "root", "")
        T.addPackagePaths()

        local function deepCopy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, entry in pairs(value) do output[key] = deepCopy(entry) end
            return output
        end

        isClient = function() return false end
        isServer = function() return true end
        local nowMs = 0
        local worldHour = 10
        PNC = {
            Core = { DeepCopy = deepCopy, Now = function() return nowMs end },
            NeedsUtils = { WorldAgeHours = function() return worldHour end },
        }

        T.load(ROOT .. "shared/PNC/Core/Provision/PNC_ProvisionRuleRegistry.lua")
        T.load("ProjectHoomans", "common_shared", "PNC/Core/Provision/Rules/PNC_FoodProvisionRule.lua")
        T.load("ProjectHoomans", "common_shared", "PNC/Core/Provision/Rules/PNC_HydrationProvisionRule.lua")
        T.load("ProjectHoomans", "common_shared", "PNC/Core/Provision/Rules/PNC_BandageProvisionRule.lua")
        T.load(ROOT .. "shared/PNC/Core/Provision/PNC_ProvisionPolicy.lua")
        T.load(ROOT .. "server/PNC/Supply/PNC_SupplyMetrics.lua")

        T.equal(#PNC.ProvisionRuleRegistry.List(), 3, "proof rules registered")
        local defaults = PNC.ProvisionPolicy.Defaults()
        T.equal(defaults.schemaVersion, 2, "policy schema")
        T.equal(defaults.revision, 1, "initial revision")
        T.equal(defaults.policies.default.food.target, 0.80, "food default")
        T.equal(defaults.policies.default.hydration.target, 0.70, "hydration default")
        T.equal(defaults.policies.default.bandage.target, 3, "bandage default")

        local migrated = PNC.ProvisionPolicy.Normalize({
            schemaVersion = 1,
            revision = 4,
            policies = {
                default = {
                    food = { enabled = true, refillBelow = 30, target = 80 },
                    hydration = { enabled = true, refillBelow = 25, target = 70 },
                    bandage = { enabled = true, refillBelow = 1, target = 3 },
                },
            },
        })
        T.equal(migrated.schemaVersion, 2, "legacy policy migrated to schema two")
        T.near(migrated.policies.default.food.refillBelow, 0.30, 0.000001, "legacy food threshold migrated")
        T.near(migrated.policies.default.food.target, 0.80, 0.000001, "legacy food target migrated")
        T.near(migrated.policies.default.hydration.target, 0.70, 0.000001, "legacy hydration target migrated")

        local invalid, reason = PNC.ProvisionPolicy.ValidateRule("food", {
            enabled = true, refillBelow = 0.90, target = 0.80,
        }, true)
        T.equal(invalid, nil, "threshold above target rejected")
        T.equal(reason, "target_below_refill", "threshold validation reason")
        invalid, reason = PNC.ProvisionPolicy.ValidateRule("food", {
            enabled = true, refillBelow = -1, target = 0.80,
        }, true)
        T.equal(reason, "field_out_of_range", "negative rejected")
        invalid, reason = PNC.ProvisionPolicy.ValidateRule("food", {
            enabled = true, refillBelow = 0.30, target = 0.80, surprise = 1,
        }, true)
        T.equal(reason, "unknown_field", "unknown field rejected")
        invalid, reason = PNC.ProvisionPolicy.ValidateSubmission({
            schemaVersion = 2, policyId = "default", rules = { unknown = {} },
        })
        T.equal(reason, "unknown_rule", "unknown rule rejected")

        local faction = {
            id = "faction_player", ownerPlayerKey = "player:owner",
            provision = defaults, memberIDs = {},
        }
        local records = {}
        PNC.Registry = {
            Get = function(id) return records[id] end,
        }
        PNC.Factions = {
            GetNPCFaction = function(id)
                return records[id] and faction or nil, "unaffiliated"
            end,
        }
        T.load(ROOT .. "server/PNC/Provision/PNC_ProvisionResolver.lua")

        local npc = {
            id = "npc_one", alive = true,
            affiliation = { factionID = faction.id, role = "resident" },
        }
        records[npc.id] = npc
        local effective = PNC.ProvisionResolver.GetEffectivePolicy(npc)
        T.equal(effective.rules.food.target, 0.80, "faction default resolved")
        T.equal(npc.provision, nil, "policy not copied to npc")

        local candidates = {}
        PNC.SupplyInventory = {
            FindPersonal = function(record, request)
                return candidates[record.id]
                    and candidates[record.id][request.resourceKind] or {}
            end,
        }
        PNC.StorageAccessPolicy = {
            Resolve = function() return nil, "storage_not_at_base" end,
        }
        PNC.SupplySelector = {
            SelectFromStorage = function() return {}, 0, {} end,
        }
        PNC.SupplyIndex = {
            Query = function(_, request)
                if request.resourceKind == "FOOD" then
                    return {{ descriptor = {
                        fullType = "Base.Apple", hunger = 0.10, thirst = 0,
                        calories = 95, quantity = 2, remainingUses = 1,
                    } }}
                end
                if request.resourceKind == "HYDRATION" then
                    return {{ descriptor = {
                        fullType = "Base.WaterBottleFull", hunger = 0,
                        thirst = 0.10, calories = 0, quantity = 1,
                        remainingUses = 3,
                    } }}
                end
                return {{ descriptor = {
                    fullType = "Base.Bandage", hunger = 0, thirst = 0,
                    calories = 0, quantity = 2, remainingUses = 1,
                } }}
            end,
        }
        PNC.Inventory = {
            GetPersistenceMode = function() return "SEED_ONLY" end,
        }
        T.load(ROOT .. "server/PNC/Provision/PNC_ProvisionEvaluator.lua")

        local function candidate(descriptor)
            return { descriptor = descriptor, item = { id = tostring(descriptor) } }
        end

        candidates[npc.id] = {
            FOOD = { candidate({ hunger = 0.10, thirst = 0, quantity = 2 }) },
            HYDRATION = { candidate({ thirst = 0.10, remainingUses = 3,
                quantity = 1 }) },
            MEDICAL = { candidate({ quantity = 2 }) },
        }
        local food = PNC.ProvisionEvaluator.Evaluate(npc, "food")
        T.near(food.onHand, 0.20, 0.000001, "food measured by vanilla utility and stack")
        T.near(food.deficit, 0.60, 0.000001, "food deficit targets vanilla utility")
        local hydration = PNC.ProvisionEvaluator.Evaluate(npc, "hydration")
        T.near(hydration.onHand, 0.30, 0.000001, "hydration remaining uses measured")
        local bandage = PNC.ProvisionEvaluator.Evaluate(npc, "bandage")
        T.equal(bandage.onHand, 2, "usable bandages counted")
        T.equal(bandage.satisfied, true, "bandage above strict threshold")
        local inspected = PNC.ProvisionEvaluator.Inspect(npc)
        T.equal(inspected.storageAccess, false, "diagnostics storage access state")
        T.equal(inspected.storageAccessReason, "storage_not_at_base",
            "diagnostics exposes provision access blocker")
        T.equal(#inspected.rules, 3, "diagnostics includes every provision rule")
        T.near(inspected.rules[1].onHand, 0.20, 0.000001, "diagnostics exposes measured carried food")
        local storageMeasurement = PNC.ProvisionEvaluator.MeasureStorage({
            inventory = {},
        })
        T.near(storageMeasurement.food.amount, 0.20, 0.000001, "diagnostics exposes colony storage hunger utility")
        T.near(storageMeasurement.food.calories, 190, 0.000001, "diagnostics exposes colony storage calories")
        T.near(storageMeasurement.hydration.amount, 0.30, 0.000001, "diagnostics exposes colony storage hydration utility")
        T.equal(storageMeasurement.bandage.amount, 2,
            "diagnostics exposes usable medicine count")

        candidates[npc.id].FOOD = {
            candidate({ hunger = 0.10, thirst = 0, quantity = 4 }),
        }
        food = PNC.ProvisionEvaluator.Evaluate(npc, "food")
        T.near(food.deficit, 0.40, 0.000001, "refill latch continues above threshold")
        candidates[npc.id].FOOD = {
            candidate({ hunger = 0.10, thirst = 0, quantity = 8 }),
        }
        food = PNC.ProvisionEvaluator.Evaluate(npc, "food")
        T.equal(food.satisfied, true, "target clears refill latch")
        candidates[npc.id].FOOD = {
            candidate({ hunger = 0.10, thirst = 0, quantity = 3 }),
        }
        food = PNC.ProvisionEvaluator.Evaluate(npc, "food")
        T.equal(food.satisfied, true, "equal threshold does not trigger")
        candidates[npc.id].FOOD = {
            candidate({ hunger = 0.29, thirst = 0, quantity = 1 }),
        }
        food = PNC.ProvisionEvaluator.Evaluate(npc, "food")
        T.near(food.deficit, 0.51, 0.000001, "strictly below threshold triggers")
        local request = PNC.ProvisionEvaluator.BuildRequest(
            npc, PNC.ProvisionRuleRegistry.Get("food"), food)
        T.equal(request.purpose, "PROVISION", "provision request purpose")
        T.near(request.required.hunger, 0.51, 0.000001, "request carries utility deficit")

        -- A queued food request may also carry hydration utility when it selects a
        -- dual-purpose item. The hydration lane must see that projected contribution
        -- instead of creating a second full request before the item arrives.
        candidates[npc.id].FOOD = {}
        candidates[npc.id].HYDRATION = {}
        npc.runtime = { provision = {
            incoming = { food = 0, hydration = 0 },
            incomingProjection = {
                food = { hunger = 0.20, thirst = 0.14 },
            },
            refilling = {}, evaluations = {}, dirtyRules = {},
        } }
        hydration = PNC.ProvisionEvaluator.Evaluate(npc, "hydration")
        T.near(hydration.incomingProjected, 0.14, 0.000001,
            "dual-purpose food hydration projection was ignored")
        T.near(hydration.available, 0.14, 0.000001,
            "projected hydration was not included in availability")
        npc.runtime = nil

        -- A critical NPC need is allowed to raise the carry target for the current
        -- response. This prevents a three-item refill batch from being mistaken for
        -- enough food when the NPC is already critically hungry.
        PNC.NeedsDefinitions = {
            SUPPLY = {
                hunger = { target = 0.10 }, thirst = { target = 0.10 },
            },
            MOODLE_THRESHOLDS = {
                hunger = { 0.15, 0.25, 0.45, 0.70 },
                thirst = { 0.12, 0.25, 0.70, 0.84 },
            },
            SUPPLY_MAX_STATE_AWARE_SELECTIONS = 64,
        }
        PNC.IndividualNeeds = {
            Get = function(record, needType)
                return record.needs and record.needs[needType]
            end,
        }
        npc.needs = { hunger = 0.93, thirst = 0.53 }
        candidates[npc.id].FOOD = {}
        food = PNC.ProvisionEvaluator.Evaluate(npc, "food")
        T.equal(food.stateAware, true, "critical hunger did not enter state-aware mode")
        T.near(food.target, 0.83, 0.000001,
            "critical hunger did not raise the effective carry target")
        local urgentRequest = PNC.ProvisionEvaluator.BuildRequest(
            npc, PNC.ProvisionRuleRegistry.Get("food"), food)
        T.equal(urgentRequest.stateAware, true,
            "critical provision request lost state-aware metadata")
        T.equal(urgentRequest.selectionLimit, 64,
            "critical provision request retained the normal three-item cap")
        npc.runtime = nil

        PNC.NPCSupplyService = {
            Process = function(raw, options)
                T.truthy(options.acquireOnly, "provision acquires only")
                T.truthy(options.ignorePersonal, "measured personal inventory skipped")
                T.truthy(options.force, "provision bypasses need-consumption cooldown")
                local record = records[raw.requesterId]
                record.processed = (record.processed or 0) + 1
                if record.shortage then
                    record.runtime.supply = { byKind = {
                        [raw.resourceKind] = { nextRetry = worldHour + 0.25 },
                    } }
                    return false, "no_supply"
                end
                return true, "acquired"
            end,
            HasRecentNeedRequest = function(record) return record.recentNeed == true end,
        }
        T.load(ROOT .. "server/PNC/Provision/PNC_ProvisionScheduler.lua")

        local provisionAtHome = true
        PNC.HomeDutyService = {
            IsAtHome = function() return provisionAtHome end,
        }

        local bootstrapRecord = {
            id = "npc_bootstrap", alive = true,
            colonyOwned = true,
            affiliation = { factionID = faction.id },
        }
        records[bootstrapRecord.id] = bootstrapRecord
        candidates[bootstrapRecord.id] = {
            FOOD = {}, HYDRATION = {}, MEDICAL = {},
        }
        PNC.Factions.List = function() return { faction } end
        PNC.Factions.GetMembers = function()
            return { { npcID = bootstrapRecord.id, alive = true } }
        end
        PNC.ProvisionScheduler.Queue = {}
        PNC.ProvisionScheduler.Queued = {}
        PNC.ProvisionScheduler.Bootstrapped = false
        PNC.ProvisionScheduler.LastPumpAt = 0
        nowMs = 1001
        T.equal(PNC.ProvisionScheduler.Pump(nowMs), 2,
            "bootstrap schedules existing faction members")
        T.equal(bootstrapRecord.processed, 2,
            "bootstrap provisions an existing saved colonist")
        PNC.Factions.List = function() return {} end
        PNC.ProvisionScheduler.Queue = {}
        PNC.ProvisionScheduler.Queued = {}
        PNC.ProvisionScheduler.LastPumpAt = 0

        for index = 1, 5 do
            local record = {
                id = "npc_queue_" .. index, alive = true,
                affiliation = { factionID = faction.id },
            }
            records[record.id] = record
            candidates[record.id] = { FOOD = {}, HYDRATION = {}, MEDICAL = {} }
            PNC.ProvisionScheduler.MarkDirty(record, "bandage")
        end
        nowMs = 2002
        T.equal(PNC.ProvisionScheduler.Pump(nowMs), 2, "bounded scheduler slice")
        T.equal(PNC.SupplyMetrics.provisionSchedulerQueueSize, 5,
            "successful deficits requeued for target verification")

        PNC.ProvisionScheduler.Queue = {}
        PNC.ProvisionScheduler.Queued = {}
        local blocked = {
            id = "npc_need", alive = true, recentNeed = true,
            affiliation = { factionID = faction.id },
        }
        records[blocked.id] = blocked
        candidates[blocked.id] = { FOOD = {}, HYDRATION = {}, MEDICAL = {} }
        PNC.ProvisionScheduler.MarkDirty(blocked, "food")
        nowMs = 3003
        PNC.ProvisionScheduler.Pump(nowMs)
        T.equal(blocked.processed, 1,
            "recent hunger check does not suppress reserve provisioning")

        PNC.ProvisionScheduler.Queue = {}
        PNC.ProvisionScheduler.Queued = {}
        local forced = {
            id = "npc_forced", alive = true,
            affiliation = { factionID = faction.id },
        }
        records[forced.id] = forced
        candidates[forced.id] = { FOOD = {}, HYDRATION = {}, MEDICAL = {} }
        local forcedCount, forcedResults =
            PNC.ProvisionScheduler.ReconcileRecord(forced)
        T.equal(forcedCount, 3, "forced provision evaluates every configured rule")
        T.equal(#forcedResults, 3, "forced provision returns one result per rule")
        T.equal(forcedResults[1].ruleId, "food", "forced result identifies food rule")
        T.equal(forcedResults[1].attempted, true,
            "forced result distinguishes an actual storage acquisition attempt")
        T.equal(forcedResults[1].reason, "acquired",
            "forced result exposes the acquisition outcome")

        PNC.ProvisionScheduler.Queue = {}
        PNC.ProvisionScheduler.Queued = {}
        local shortage = {
            id = "npc_shortage", alive = true, shortage = true,
            affiliation = { factionID = faction.id },
        }
        records[shortage.id] = shortage
        candidates[shortage.id] = { FOOD = {}, HYDRATION = {}, MEDICAL = {} }
        PNC.ProvisionScheduler.MarkDirty(shortage, "bandage")
        nowMs = 4004
        PNC.ProvisionScheduler.Pump(nowMs)
        T.equal(shortage.processed, 1, "storage shortage attempted once")
        T.equal(PNC.ProvisionScheduler.Queue[1].readyAt, worldHour + 0.25,
            "storage shortage waits for supply retry deadline")
        nowMs = 5005
        PNC.ProvisionScheduler.Pump(nowMs)
        T.equal(shortage.processed, 1, "retry deadline prevents query spam")

        PNC.ProvisionScheduler.Queue = {}
        PNC.ProvisionScheduler.Queued = {}
        local awayProvision = {
            id = "npc_away_provision", alive = true,
            affiliation = { factionID = faction.id },
        }
        records[awayProvision.id] = awayProvision
        candidates[awayProvision.id] = { FOOD = {}, HYDRATION = {}, MEDICAL = {} }
        provisionAtHome = false
        worldHour = 12
        PNC.ProvisionScheduler.MarkDirty(awayProvision, "food")
        nowMs = 6006
        PNC.ProvisionScheduler.Pump(nowMs)
        T.equal(awayProvision.processed, nil,
            "abstract provision waits while the NPC is away from home")
        provisionAtHome = true
        worldHour = 13
        nowMs = 7007
        PNC.ProvisionScheduler.Pump(nowMs)
        T.equal(awayProvision.processed, 1,
            "abstract provision acquires after the NPC reaches home")

        local saved = 0
        PNC.PlayerCharacters = {
            GetEntityKey = function(player) return player.key end,
        }
        PNC.Factions.GetPlayerFaction = function(player)
            if player.factionID ~= faction.id then return nil, "unaffiliated" end
            return deepCopy(faction)
        end
        PNC.Factions.SetProvisionPolicy = function(id, value)
            if id ~= faction.id then return false, "faction_not_found" end
            faction.provision = deepCopy(value)
            return true, "updated"
        end
        PNC.Factions.Commit = function() saved = saved + 1 return true end
        PNC.ProvisionScheduler.MarkFactionDirty = function() return 0 end
        GlobalModData = { save = function() end }
        T.load(ROOT .. "server/PNC/Provision/PNC_ProvisionPolicyService.lua")

        local submission = {
            schemaVersion = 2, policyId = "default", expectedRevision = 1,
            rules = deepCopy(defaults.policies.default),
        }
        submission.rules.parentPolicyId = nil
        submission.rules.bandage.target = 5
        local ok
        ok, reason = PNC.ProvisionPolicyService.Apply({
            key = "player:intruder", factionID = faction.id,
        }, submission)
        T.equal(ok, false, "other faction member cannot modify owner policy")
        T.equal(reason, "not_faction_owner", "ownership rejection")
        ok, reason = PNC.ProvisionPolicyService.Apply({
            key = "player:owner", factionID = faction.id,
        }, submission)
        T.equal(ok, true, "owner applies policy")
        T.equal(faction.provision.revision, 2, "revision increments once")
        T.equal(faction.provision.policies.default.bandage.target, 5,
            "authoritative policy persisted")
        T.equal(saved, 1, "faction registry saved")

        PNC.ProvisionRuleRegistry.Register({
            id = "dummy_radio", category = "utility", mode = "EXACT",
            selector = "RADIO", measure = "COUNT", defaults = {
                enabled = false, target = 1,
            }, ui = { labelKey = "dummy", descriptionKey = "dummy_desc",
                measureKey = "dummy_measure", fields = {
                    { id = "target", type = "number", min = 0, max = 1, step = 1 },
                } },
        })
        PNC.Client = {
            RequestColonyManagement = function()
                return true, "snapshot_requested"
            end,
            RequestColonyAction = function(action, args)
                T.equal(action, "provision_set", "model submits colony action")
                T.truthy(args.submission.rules.dummy_radio,
                    "dummy registry rule submitted without UI special case")
                return true, "sent"
            end,
        }
        local UIModel = T.load(ROOT
            .. "client/PNC/UI/Provision/PNC_ProvisionSettingsModel.lua")
        local model = UIModel.New({ provision = faction.provision,
            policyId = "default", canEdit = true })
        T.truthy(model:Get("dummy_radio"), "new registry rule appears in model")
        model:Set("bandage", "target", 7)
        T.equal(faction.provision.policies.default.bandage.target, 5,
            "working copy does not mutate authoritative policy")
        model:ResetDefaults()
        T.equal(model:Get("bandage").target, 3, "reset uses registry defaults")
        ok = model:Submit()
        T.equal(ok, true, "valid working copy submits")

        local injectedSubmission
        local injectedClient = {
            Submit = function(submission)
                injectedSubmission = submission
                return true, "injected"
            end,
        }
        local injectedModel = UIModel.New({ provision = faction.provision,
            policyId = "default", canEdit = true }, injectedClient)
        injectedModel:Set("bandage", "target", 6)
        ok, reason = injectedModel:Submit()
        T.equal(ok, true, "injected client submits")
        T.equal(reason, "injected", "injected client reason")
        T.equal(injectedSubmission.rules.bandage.target, 6,
            "model passes validated submission to client boundary")

        PNC.Network = { ClientState = {
            lastColonyManagementReceiveAt = 12,
            colonyManagement = {
                provisionSettings = { marker = "snapshot" },
                actionResult = { action = "provision_set", ok = true },
            },
        } }
        T.equal(PNC.ProvisionSettingsClient.CurrentSnapshot().marker, "snapshot",
            "client boundary current snapshot")
        local update = PNC.ProvisionSettingsClient.ReadUpdate(11)
        T.equal(update.receivedAt, 12, "client boundary receive time")
        T.equal(update.result.action, "provision_set", "client boundary result")
        T.equal(PNC.ProvisionSettingsClient.ReadUpdate(12), nil,
            "client boundary ignores stale state")
        ok, reason = PNC.ProvisionSettingsClient.RequestSnapshot()
        T.equal(ok, true, "client boundary requests snapshot")
        T.equal(reason, "snapshot_requested", "client boundary snapshot reason")

        local windowSource = T.read(
            "ProjectHoomans", "client", "PNC/UI/Provision/PNC_ProvisionSettingsWindow.lua"
        )
        local layoutSource = T.read(
            "ProjectHoomans", "client",
            "PNC/UI/Provision/PNC_ProvisionSettingsWindow_Layout.lua"
        )
        T.equal(windowSource:find("PNC.Client.", 1, true), nil,
            "Provision window bypasses client boundary")
        T.equal(windowSource:find("PNC.Network.ClientState", 1, true), nil,
            "Provision window reads raw network state")
        T.truthy(windowSource:find("Client.ReadUpdate", 1, true),
            "Provision window consumes client update boundary")
        T.contains(windowSource, "PNC_ProvisionSettingsWindow_Layout",
            "Provision window does not load its modular layout")
        T.contains(layoutSource, "function ISPNCProvisionSettingsWindow:onResponsiveLayout",
            "Provision layout module does not own responsive layout")
    end)

    T.test("unified_loadout_and_provision", function()
        -- uses shared kernel T
        local SHARED = T.path("ProjectHoomans", "shared", "PNC/Core/")

        -- 1. Unified ReconcileBestLoadout (bags + armor + skill-weighted weapons)
        PNC = {
            Inventory = {
                Internal = {
                    normalizeString = function(v) return type(v) == "string" and v ~= "" and v or nil end,
                    normalizeItemWeightReduction = function(v)
                        local n = tonumber(v) or 0
                        if n > 1 then n = n / 100 end
                        return math.max(0, math.min(0.95, n))
                    end,
                    getContainerRawWeight = function() return 0 end,
                    shallowArrayCopy = function(t)
                        local out = {}
                        for i = 1, #(t or {}) do out[i] = t[i] end
                        return out
                    end,
                    getItemWeight = function() return 0.5 end,
                },
                EnsureRecordInventory = function(rec) return rec.inventory end,
                ClearWorn = function(rec, id)
                    local item = rec.inventory.items[id]
                    if item and item.wornSlot then
                        rec.inventory.worn[item.wornSlot] = nil
                        item.wornSlot = nil
                    end
                    return true
                end,
                SetWorn = function(rec, id, slot)
                    local item = rec.inventory.items[id]
                    if not item then return false end
                    rec.inventory.worn[slot] = id
                    item.wornSlot = slot
                    return true
                end,
                SetEquipped = function(rec, slot, id)
                    rec.inventory.equipped[slot] = id
                    return true
                end,
                ApplyDelta = function() return true end,
            },
        }

        package.loaded["PNC/Core/Identity/PNC_Identity_Appearance"] = {
            WornSlotsConflict = function(a, b) return a == b end,
        }

        T.load(SHARED .. "Inventory/PNC_Inventory/Model/PNC_Inventory_BagAdoption.lua")

        local npc = {
            id = "npc_1",
            skills = { Axe = 6, Blunt = 0, Aiming = 0 },
            inventory = {
                worn = {
                    Back = "bag_small",
                    Jacket = "jacket_cloth",
                },
                equipped = {
                    primary = "bat_old",
                },
                containers = {
                    bag_small_c = { maxWeight = 12, items = {} },
                    bag_mil_c = { maxWeight = 28, items = {} },
                },
                items = {
                    bag_small = { id = "bag_small", type = "Base.Bag_Schoolbag", wornSlot = "Back", wearableSlot = "Back", bagContainer = "bag_small_c", maxWeight = 12, weightReduction = 60 },
                    bag_mil = { id = "bag_mil", type = "Base.Bag_ALICEpack_Army", wearableSlot = "Back", bagContainer = "bag_mil_c", maxWeight = 28, weightReduction = 87 },
                    jacket_cloth = { id = "jacket_cloth", type = "Base.Jacket_WhiteTINT", wornSlot = "Jacket", wearableSlot = "Jacket", biteDefense = 10, scratchDefense = 20, condition = 10, conditionMax = 10 },
                    jacket_leather = { id = "jacket_leather", type = "Base.JacketLong_Random", wearableSlot = "Jacket", biteDefense = 30, scratchDefense = 50, bulletDefense = 10, condition = 10, conditionMax = 10 },
                    bat_old = { id = "bat_old", type = "Base.BaseballBat", isWeapon = true, weaponSkill = "Blunt", minDamage = 0.8, maxDamage = 1.1, maxRange = 1.25, condition = 10, conditionMax = 10 },
                    axe_fire = { id = "axe_fire", type = "Base.Axe", isWeapon = true, weaponSkill = "Axe", minDamage = 0.8, maxDamage = 1.4, maxRange = 1.25, condition = 10, conditionMax = 10 },
                    pistol_empty = { id = "pistol_empty", type = "Base.Pistol", isWeapon = true, isRanged = true, hasAmmo = false, minDamage = 2.0, maxDamage = 3.0, maxRange = 10, condition = 10, conditionMax = 10 },
                },
            },
        }

        local changed, summary = PNC.Inventory.ReconcileBestLoadout(npc, "trade_upgrade")
        T.truthy(changed, "ReconcileBestLoadout upgrades bag, armor, and skill-matched weapon")
        T.equal(summary.bags, 1, "upgraded to military backpack")
        T.equal(summary.armor, 1, "upgraded to leather jacket")
        T.equal(summary.weapons, 1, "upgraded to fire axe matching Axe skill (ignoring empty pistol)")
        T.equal(npc.inventory.worn.Back, "bag_mil", "military backpack is worn")
        T.equal(npc.inventory.worn.Jacket, "jacket_leather", "leather jacket is worn")
        T.equal(npc.inventory.equipped.primary, "axe_fire", "fire axe is equipped as primary")

        -- 2. Provision rules register weapon_upgrade, armor_upgrade, and bag_upgrade
        local registeredRules = {}
        PNC.ProvisionRuleRegistry = {
            Register = function(def) registeredRules[def.id] = def end,
        }
        T.load("ProjectHoomans", "common_shared", "PNC/Core/Provision/Rules/PNC_WeaponProvisionRule.lua")
        T.load("ProjectHoomans", "common_shared", "PNC/Core/Provision/Rules/PNC_ArmorProvisionRule.lua")
        T.load("ProjectHoomans", "common_shared", "PNC/Core/Provision/Rules/PNC_BagProvisionRule.lua")
        T.truthy(registeredRules["weapon_upgrade"], "weapon_upgrade rule registered")
        T.truthy(registeredRules["armor_upgrade"], "armor_upgrade rule registered")
        T.truthy(registeredRules["bag_upgrade"], "bag_upgrade rule registered")
        T.equal(registeredRules["weapon_upgrade"].defaults.enabled, false, "weapon_upgrade has per-type enabled toggle")
        T.equal(registeredRules["bag_upgrade"].defaults.enabled, true, "bag_upgrade defaults enabled")
    end)

    T.test("unique_npc_editor_transfer", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "client" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "client" },
            { "PsychopatzCore", "shared" },
        })

        local function javaList(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
            }
        end

        local function nativeItem(id, fullType, options)
            options = options or {}
            local nested = options.nested
            return {
                getID = function() return id end,
                getFullType = function() return fullType end,
                getDisplayName = function() return fullType end,
                isFavorite = function() return options.favorite == true end,
                isEquipped = function() return options.equipped == true end,
                getItemContainer = function() return nested end,
                getModData = function() return options.modData end,
            }
        end

        local ordinary = nativeItem("ordinary", "Base.Hotdog")
        local favorite = nativeItem("favorite", "Base.Magazine", { favorite = true })
        local equipped = nativeItem("equipped", "Base.Katana", { equipped = true })
        local identityCard = nativeItem("card", "Base.IDcard")
        local bagContents = javaList({ ordinary })
        local bag = nativeItem("bag", "Base.Bag", {
            nested = { getItems = function() return bagContents end },
        })
        local playerItems = { ordinary, favorite, equipped, identityCard, bag }
        local player = {
            getInventory = function()
                return { getItems = function() return javaList(playerItems) end }
            end,
            isEquipped = function(_, item) return item == equipped end,
            getPrimaryHandItem = function() return nil end,
            getSecondaryHandItem = function() return nil end,
            getWornItems = function() return javaList({}) end,
            getAttachedItems = function() return javaList({}) end,
        }

        local addedSpecs = {}
        local removed = false
        local draftRecord = {
            inventory = {
                revision = 0,
                items = {},
                containers = { root = { items = {} } },
            },
        }

        PNC = {
            Inventory = {
                Internal = {},
                CaptureNativeItem = function(item)
                    return {
                        type = item:getFullType(),
                        stack = 1,
                        itemState = { visualTextureChoice = 2 },
                    }
                end,
                AddItems = function(_, specs)
                    for _, spec in ipairs(specs or {}) do
                        addedSpecs[#addedSpecs + 1] = spec
                        local id = "copy-" .. tostring(#addedSpecs)
                        draftRecord.inventory.items[id] = {
                            id = id,
                            type = spec.type,
                            stack = spec.stack or 1,
                            itemState = spec.itemState,
                            templateKey = spec.templateKey,
                        }
                        draftRecord.inventory.containers.root.items[#draftRecord
                            .inventory.containers.root.items + 1] = id
                    end
                    return true, "added", { "copy-" .. tostring(#addedSpecs) }
                end,
                RemoveItems = function()
                    removed = true
                    return false, "unexpected_player_remove"
                end,
            },
            Equipment = {
                CreateItem = function(fullType)
                    return {
                        getDisplayName = function() return fullType end,
                        getDisplayCategory = function() return "Item" end,
                        getTex = function() return nil end,
                        getActualWeight = function() return 1 end,
                    }
                end,
            },
        }

        package.preload["PNC/00_PNC_Init"] = function() return PNC end
        package.preload["PNC/Identity/PNC_UniqueNPCDraft"] =
            function()
                return {
                    EnsureRuntimeRecord = function() return draftRecord end,
                    SyncFromRuntime = function() return true end,
                }
            end
        package.preload["PNC/UI/Communities/PNC_ColonyStorageViewModel"] =
            function() return {} end

        getSpecificPlayer = function() return player end

        T.load("ProjectHoomans", "client", "PNC/UI/Inventory/PNC_InventoryUI_Model.lua")
        T.load("ProjectHoomans", "client",
            "PNC/UI/Inventory/PNC_InventoryTransferEndpoint.lua")

        local model = PNC.InventoryUIModel
        T.equal(model.GetPlayerItemTransferBlockReason(ordinary, player), nil,
            "ordinary item remains transferable")
        T.equal(model.GetPlayerItemTransferBlockReason(favorite, player), "favorite",
            "favorite item is protected")
        T.equal(model.GetPlayerItemTransferBlockReason(equipped, player), "equipped",
            "equipped item is protected")
        T.equal(model.GetPlayerItemTransferBlockReason(bag, player),
            "container_not_empty", "non-empty bag is protected")

        local endpoint = PNC.InventoryTransferEndpoint.LocalDraft({})
        local ok, reason, details = endpoint:send("to_target", {
            itemIDs = { "ordinary", "favorite", "equipped", "card", "bag" },
        }, "root")
        T.equal(ok, true, "bulk copy succeeds with valid items present")
        T.equal(reason, "added", "bulk copy reports success")
        T.equal(#addedSpecs, 1, "bulk copy skips protected items")
        T.equal(addedSpecs[1].type, "Base.Hotdog",
            "bulk copy retains the valid item type")
        T.equal(details.skippedReasons.favorite, 1,
            "bulk copy reports favorite skip")
        T.equal(details.skippedReasons.equipped, 1,
            "bulk copy reports equipped skip")
        T.equal(details.skippedReasons.item_off_limits, 1,
            "bulk copy reports forbidden skip")
        T.equal(details.skippedReasons.container_not_empty, 1,
            "bulk copy reports container skip")
        T.falsy(removed, "local editor copy never removes player items")

        for _ = 1, 4 do
            local copied, copiedReason = endpoint:send("to_target", {
                itemIDs = { "ordinary" },
            }, "root")
            T.equal(copied, true, "repeated copy succeeds")
            T.equal(copiedReason, "added", "repeated copy reports success")
        end
        T.equal(#addedSpecs, 5, "repeated copies increment the NPC quantity")
        T.equal(addedSpecs[5].itemState.visualTextureChoice, 2,
            "repeated copies preserve item metadata")
        local npcRows = model.BuildNPCRows(
            draftRecord.inventory, "root", {})
        T.equal(npcRows[1].groupHeader, true,
            "identical repeated copies are grouped in the NPC list")
        T.equal(npcRows[1].stack, 5,
            "NPC list displays repeated copies as quantity five")
    end)

    T.test("world_item_context_perf", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "common" },
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
        })

        local nowMs = 10000
        local worldHours = 24.0
        local moveCalls = {}
        local animRequests = {}
        local broadcasts = {}
        local leaseState = {}
        local taskReevalCount = 0

        isServer = function() return true end
        isClient = function() return false end

        SafeHouse = {
            _list = {},
            getSafehouseList = function() return SafeHouse._list end,
        }

        local grid = {}
        local function squareKey(x, y, z)
            return tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z or 0)
        end

        local function makeMockItem(spec)
            local item = {
                id = spec.id or ("item_" .. tostring(math.random(100000, 999999))),
                fullType = spec.fullType,
                displayName = spec.displayName or spec.fullType,
                category = spec.category or "Item",
                fabricType = spec.fabricType,
                isClothing = spec.isClothing == true,
                isFood = spec.isFood == true,
                hungChange = spec.hungChange,
                rotten = spec.rotten == true,
                poison = spec.poison == true,
                burnt = spec.burnt == true,
                favorite = spec.favorite == true,
                dirtyness = spec.dirtyness or 0,
                bloodLevel = spec.bloodLevel or 0,
                _container = nil,
            }
            function item:getID() return self.id end
            function item:getFullType() return self.fullType end
            function item:getDisplayName() return self.displayName end
            function item:getName() return self.displayName end
            function item:getCategory() return self.category end
            function item:getFabricType() return self.fabricType end
            function item:IsClothing() return self.isClothing end
            function item:IsFood() return self.isFood end
            function item:getHungChange() return self.hungChange end
            function item:isRotten() return self.rotten end
            function item:isPoison() return self.poison end
            function item:isBurnt() return self.burnt end
            function item:isFavorite() return self.favorite end
            function item:isEquipped() return false end
            function item:getDirtyness() return self.dirtyness end
            function item:getBloodlevel() return self.bloodLevel end
            function item:getContainer() return self._container end
            return item
        end

        local function makeMockContainer(items)
            local container = { _items = {} }
            function container:getItems() return self._items end
            function container:DoRemoveItem(target)
                for index = #self._items, 1, -1 do
                    if self._items[index] == target then
                        table.remove(self._items, index)
                        return true
                    end
                end
                return false
            end
            for index = 1, #(items or {}) do
                items[index]._container = container
                container._items[#container._items + 1] = items[index]
            end
            return container
        end

        local function makeSquare(x, y, z)
            z = z or 0
            local sq = { x = x, y = y, z = z, _objects = {}, _corpses = {}, _worldObjects = {} }
            function sq:getX() return self.x end
            function sq:getY() return self.y end
            function sq:getZ() return self.z end
            function sq:getObjects() return self._objects end
            function sq:getStaticMovingObjects() return self._corpses end
            function sq:getWorldObjects() return self._worldObjects end
            function sq:transmitRemoveItemFromSquare(wo)
                for i = #self._worldObjects, 1, -1 do
                    if self._worldObjects[i] == wo then
                        table.remove(self._worldObjects, i)
                        return true
                    end
                end
                return false
            end
            grid[squareKey(x, y, z)] = sq
            return sq
        end

        local function addContainerToSquare(sq, items)
            local cont = makeMockContainer(items)
            sq._objects[#sq._objects + 1] = {
                getObjectName = function() return "Container" end,
                getContainer = function() return cont end,
                getContainerCount = function() return 1 end,
                getContainerByIndex = function() return cont end,
            }
            return cont
        end

        local function addCorpseToSquare(sq, items)
            local cont = makeMockContainer(items)
            sq._corpses[#sq._corpses + 1] = {
                isDeadBody = true,
                getObjectName = function() return "Corpse" end,
                getContainer = function() return cont end,
            }
            return cont
        end

        local function addFloorItemToSquare(sq, item)
            local wo = {
                getItem = function() return item end,
            }
            sq._worldObjects[#sq._worldObjects + 1] = wo
            return wo
        end

        local mockCell = {
            getGridSquare = function(_, x, y, z)
                return grid[squareKey(math.floor(x), math.floor(y), math.floor(z or 0))]
            end,
        }
        function getCell() return mockCell end

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        PNC = {
            Core = {
                Now = function() return nowMs end,
                DeepCopy = function(v)
                    if type(v) ~= "table" then return v end
                    local out = {}
                    for k, entry in pairs(v) do out[k] = PNC.Core.DeepCopy(entry) end
                    return out
                end,
                IsAuthority = function() return true end,
            },
            Const = {
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                TACTICAL_CLASS_COLONIST = "colonist",
                TACTICAL_CLASS_NEUTRAL = "neutral",
                TACTICAL_CLASS_HOSTILE = "hostile",
                ORDER_FOLLOW = "follow",
                BANDAGE_TYPES = {
                    "Base.AlcoholBandage", "Base.Bandage", "Base.Bandaid",
                    "Base.AlcoholRippedSheets", "Base.RippedSheets",
                    "Base.DenimStrips", "Base.LeatherStrips",
                    "Base.BandageDirty", "Base.RippedSheetsDirty",
                },
            },
            Registry = {
                Data = {},
                Get = function(id) return PNC.Registry.Data[tostring(id)] end,
                GetLiveZombie = function(id)
                    local r = PNC.Registry.Data[tostring(id)]
                    return r and r._body or nil
                end,
                MarkDirty = function() end,
            },
            Network = {
                BroadcastRecord = function(record, eventName)
                    broadcasts[#broadcasts + 1] = { id = record.id, event = eventName }
                end,
            },
            Inventory = {
                EnsureRecordInventory = function(record)
                    record.inventory = record.inventory or { items = {}, maxWeight = 20 }
                    record.inventory.items = record.inventory.items or {}
                    return record.inventory
                end,
                CanAccept = function(record, specs)
                    local used = 0
                    for _, item in pairs((record.inventory and record.inventory.items) or {}) do
                        used = used + (tonumber(item.stack) or 1) * 0.2
                    end
                    return (used + #specs * 0.2) <= (record.inventory and record.inventory.maxWeight or 20)
                end,
                GetEncumbranceState = function(record)
                    local maxW = (record.inventory and record.inventory.maxWeight) or 20
                    return { usedWeight = 0, maxWeight = maxW, ratio = 0 }
                end,
                AddItems = function(record, specs)
                    record.inventory = record.inventory or { items = {}, maxWeight = 20 }
                    record.inventory.items = record.inventory.items or {}
                    local ids = {}
                    for index = 1, #specs do
                        local id = tostring(specs[index].type) .. ":" .. tostring(math.random(10000, 99999))
                        record.inventory.items[id] = {
                            id = id,
                            type = specs[index].type,
                            stack = tonumber(specs[index].stack) or 1,
                        }
                        ids[#ids + 1] = id
                    end
                    return true, "added", ids
                end,
                MaterializeItem = function() end,
            },
            BehaviorCommon = {
                GetOwner = function(record) return record and record._owner or nil end,
                HaltMovement = function() return true end,
                MoveRecord = function(record, body, tx, ty, tz)
                    moveCalls[#moveCalls + 1] = { id = record.id, tx = tx, ty = ty, tz = tz }
                    local dx = tx - record.x
                    local dy = ty - record.y
                    local dist = math.sqrt(dx * dx + dy * dy)
                    if dist <= 1.2 then
                        record.x, record.y, record.z = tx, ty, tz
                        body.x, body.y, body.z = tx, ty, tz
                        return true, "arrived"
                    end
                    local step = 1.5
                    record.x = record.x + (dx / dist) * step
                    record.y = record.y + (dy / dist) * step
                    body.x, body.y = record.x, record.y
                    return true, "moving"
                end,
            },
            AnimationScenes = {
                Request = function(record, _, sceneId)
                    animRequests[#animRequests + 1] = { id = record.id, scene = sceneId }
                    return true
                end,
                Interrupt = function() end,
            },
            PathService = {
                IsSquareWalkable = function(x, y)
                    return not (grid[squareKey(x, y, 0)] and grid[squareKey(x, y, 0)]._blocked == true)
                end,
            },
            TaskLeaseService = {
                ForNPC = function(npcId) return leaseState[tostring(npcId)] end,
            },
            Tasking = {
                Providers = {},
                Commands = {
                    RegisterProvider = function(domain, provider)
                        PNC.Tasking.Providers[domain] = provider
                        return true
                    end,
                    SetPhase = function() end,
                    Complete = function(leaseId)
                        for npcId, l in pairs(leaseState) do
                            if l.leaseId == leaseId then leaseState[npcId] = nil end
                        end
                        return true
                    end,
                    CancelForNPC = function(npcId)
                        leaseState[tostring(npcId)] = nil
                        return true
                    end,
                    ReevaluateNow = function()
                        taskReevalCount = taskReevalCount + 1
                        return true
                    end,
                },
            },
            ModDataStore = {
                Read = function() return nil end,
                Write = function() return true end,
                Check = function(raw) return raw == nil and "empty_state" or nil end,
                Mark = function() end,
            },
            PlayerCharacters = {
                GetEntityKey = function(player) return player and player._key or nil end,
            },
            IndividualNeeds = {
                Get = function(record, needType)
                    return record.needs and record.needs[needType] or 0
                end,
            },
            NeedsUtils = { WorldAgeHours = function() return worldHours end },
            NeedsDefinitions = { SUPPLY = { hunger = { trigger = 0.40 } } },
            SupplyMetrics = { Increment = function() end, Set = function() end },
            SupplyInventory = {
                Commands = { EnsurePersonalInventory = function() end },
                Queries = {
                    FindPersonal = function(record, request)
                        local out = {}
                        for _, item in pairs((record.inventory and record.inventory.items) or {}) do
                            if request.resourceKind == "MEDICAL"
                                and PNC.Treatment.IsBandageType(item.type)
                                and not string.find(item.type, "Dirty", 1, true)
                            then
                                out[#out + 1] = { descriptor = { quantity = item.stack or 1, bandage = true } }
                            end
                        end
                        return out
                    end,
                },
            },
            NPCSupplyService = {
                Process = function() return false, "no_supply" end,
                ClearRetry = function() end,
            },
            Factions = {
                GetNPCFaction = function() return nil, "npc_faction_missing" end,
            },
        }

        local CoreZones = require "PsychopatzCore/World/PC_ZoneRegistry"
        local GridRegion = require "PsychopatzCore/World/PC_GridRegion"

        PNC.Types = PNC.Types or {}
        T.load("ProjectHoomans", "shared", "PNC/Core/WorldItems/PNC_WorldItemCategories.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Types/PNC_Types_TacticalClasses.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_Treatment/PNC_Treatment_Policy.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_Treatment/PNC_Treatment_Inventory.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Provision/PNC_ProvisionRuleRegistry.lua")
        T.load("ProjectHoomans", "common_shared", "PNC/Core/Provision/Rules/PNC_BandageProvisionRule.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Provision/PNC_ProvisionPolicy.lua")

        T.load("ProjectHoomans", "server", "PNC/WorldItems/PNC_WorldItemContext.lua")
        T.load("ProjectHoomans", "server", "PNC/Scavenge/PNC_ScavengePolicy.lua")
        T.load("ProjectHoomans", "server", "PNC/Scavenge/PNC_ScavengeRuntime.lua")
        T.load("ProjectHoomans", "server", "PNC/WorldItems/PNC_WorldItemService.lua")
        T.load("ProjectHoomans", "server", "PNC/WorldItems/PNC_WorldItemExecutor.lua")
        T.load("ProjectHoomans", "server", "PNC/Provision/PNC_ProvisionResolver.lua")
        T.load("ProjectHoomans", "server", "PNC/Provision/PNC_ProvisionEvaluator.lua")
        T.load("ProjectHoomans", "server", "PNC/Provision/PNC_ProvisionScheduler.lua")

        local Context = PNC.WorldItemContext
        local Service = PNC.WorldItemService
        local Executor = PNC.WorldItemExecutor

        local function makeBody(x, y, z)
            return {
                x = x, y = y, z = z or 0,
                getX = function(s) return s.x end,
                getY = function(s) return s.y end,
                getZ = function(s) return s.z end,
                faceLocation = function() end,
            }
        end

        local function makeNPC(id, x, y, tacticalClass)
            local npc = {
                id = tostring(id),
                alive = true,
                presenceState = "live",
                tacticalClass = tacticalClass or "neutral",
                x = x, y = y, z = 0,
                needs = { hunger = 0 },
                inventory = { items = {}, maxWeight = 20 },
                runtime = {},
                _body = makeBody(x, y, 0),
            }
            PNC.Registry.Data[npc.id] = npc
            return npc
        end

        -- 1. Zone & Safehouse theft protection + allowRestrictedZones flag.
        do
            SafeHouse._list = {
                { getX = function() return 20 end, getY = function() return 20 end,
                  getW = function() return 5 end, getH = function() return 5 end },
            }
            CoreZones.register({
                id = "base:p1", ownerType = "projecthoomans.base", ownerId = "b1", type = "base",
                geometry = GridRegion.normalize({ levels = { [0] = { rows = { [32] = { 30, 35 } } } } }),
            })
            Context.InvalidateCache()

            local sqSafe = makeSquare(22, 22, 0)
            addContainerToSquare(sqSafe, {
                makeMockItem({ fullType = "Base.Bandage", category = "FirstAid" }),
            })
            local sqBase = makeSquare(32, 32, 0)
            addFloorItemToSquare(sqBase, makeMockItem({
                fullType = "Base.Tshirt_DefaultTEXTURE", isClothing = true, fabricType = "Cotton",
            }))

            local probe = makeNPC("zone-probe", 22, 22, "neutral")
            local blockedSafe = Context.FindBestCandidate(probe, {
                x = 22, y = 22, radius = 4, filter = { categories = { medical = true } },
            })
            T.falsy(blockedSafe, "safehouse container items are blocked by default")

            local thiefAllowed = Context.FindBestCandidate(probe, {
                x = 22, y = 22, radius = 4, allowRestrictedZones = true,
                filter = { categories = { medical = true } },
            })
            T.truthy(thiefAllowed and thiefAllowed.itemCtx.fullType == "Base.Bandage",
                "allowRestrictedZones opt-in unlocks restricted zone lookup for future thief NPCs")

            local probeBase = makeNPC("base-probe", 32, 32, "neutral")
            local blockedBase = Context.FindBestCandidate(probeBase, {
                x = 32, y = 32, radius = 4, filter = { mode = "rip_bandage" },
            })
            T.falsy(blockedBase, "player base zone floor clothing is blocked by default")
        end

        -- 2. Neutral NPC non-unlimited bandages + bandage provision triggering corpse cloth rip.
        do
            SafeHouse._list = {}
            grid = {}
            Context.InvalidateCache()

            local neutral = makeNPC("neutral-rip", 10, 10, "neutral")
            T.truthy(PNC.Treatment.RequiresNPCMedicalItem(neutral),
                "neutral NPC requires real medical items (no abstract unlimited bandages)")

            -- AI-owned NPCs skip heavy world-item rip scans (they use fast-rip animation in BehaviorTreatment).
            local aiRipOk, aiRipReason = Service.RequestBandageRip(neutral, { urgent = true })
            T.equal(aiRipOk, false, "AI-owned NPC bypasses world-item rip scan")
            T.equal(aiRipReason, "ai_uses_fast_rip")

            -- Player-owned following companion rips cloth from nearby corpses.
            local follower = makeNPC("follower-rip", 10, 10, "colonist")
            follower.recruited = true
            follower.orderSpec = { kind = "follow" }

            local corpseSq = makeSquare(13, 10, 0)
            local shirt = makeMockItem({
                fullType = "Base.Shirt_White", displayName = "Cotton Shirt",
                isClothing = true, fabricType = "Cotton",
            })
            local ring = makeMockItem({
                fullType = "Base.Ring_Left_RingFinger_Gold", displayName = "Gold Ring",
                category = "Clothing", displayCategory = "Accessory",
            })
            local corpseCont = addCorpseToSquare(corpseSq, { shirt, ring })

            local okFolRip = Service.RequestBandageRip(follower, { urgent = true, now = nowMs + 5000 })
            T.truthy(okFolRip, "following colonist schedules corpse-only rip task")

            local cands = Executor.GetCandidates(follower.id)
            T.equal(#cands, 1, "following colonist schedules world_item rip task")
            T.equal(cands[1].kind, "RIP_CLOTHING", "task intent is RIP_CLOTHING")
            local lease = { leaseId = "lease-rip-1", npcId = follower.id, sourceRef = cands[1].sourceRef }
            leaseState[follower.id] = lease
            T.truthy(Executor.Start(lease), "rip lease starts")

            Executor.Tick(lease)
            T.truthy(#moveCalls >= 1, "colonist moves toward corpse before ripping")
            T.equal(#corpseCont._items, 2, "clothing stays in corpse while colonist is still walking")

            for _ = 1, 5 do
                nowMs = nowMs + 100
                Executor.Tick(lease)
            end
            T.equal(animRequests[#animRequests].scene, "scavenge.rip",
                "colonist plays scavenge.rip animation at corpse")

            nowMs = nowMs + 1500
            Executor.Tick(lease)
            T.equal(#corpseCont._items, 1, "ripped clothing removed from corpse container")
            T.truthy(PNC.Treatment.HasNPCBandage(follower),
                "following colonist gained usable ripped sheets from corpse clothing")

            -- Modular CorpseDumpLoot finds tag-matched jewelry (e.g. Ring/Accessory) strictly inside dump zone.
            local mockBase = { id = "base_dump_test" }
            local origHaul = PNC.CorpseHaulService
            PNC.CorpseHaulService = {
                Internal = {
                    configurationFor = function()
                        return {
                            facilityId = "fac_dump_1",
                            destinationRegion = { levels = { [0] = { rows = { [10] = { 12, 14 } } } } },
                        }
                    end,
                },
            }
            PNC.CorpseDumpLoot.InvalidateCache("base_dump_test")
            local jewelCand = PNC.CorpseDumpLoot.FindBestItem(follower, mockBase, { tags = { "Ring", "Accessory" } }, { now = nowMs + 100 })
            T.truthy(jewelCand ~= nil and jewelCand.fromCorpseDump == true,
                "CorpseDumpLoot finds jewelry tag match inside Corpse Dump Zone")
            T.equal(jewelCand.item, ring, "CorpseDumpLoot matched the Gold Ring on dump corpse")
            PNC.CorpseHaulService = origHaul
        end

        -- 3. Autonomous food scavenging (skips rotten food, walks to container, grabs beans).
        do
            grid = {}
            Context.InvalidateCache()
            local hungry = makeNPC("hungry-1", 50, 50, "neutral")
            hungry.needs.hunger = 0.65

            local shelfSq = makeSquare(54, 50, 0)
            shelfSq._blocked = true
            local rottenApple = makeMockItem({
                fullType = "Base.Apple", isFood = true, hungChange = -15, rotten = true,
            })
            local cannedBeans = makeMockItem({
                fullType = "Base.CannedBeans", isFood = true, hungChange = -30, rotten = false,
            })
            local cont = addContainerToSquare(shelfSq, { rottenApple, cannedBeans })
            makeSquare(53, 50, 0) -- adjacent walkable approach tile

            local triggered = Service.TickAutonomous(hungry, nowMs + 10000)
            T.truthy(triggered, "hungry NPC triggers autonomous food scavenge")

            local intent = Service.GetActiveIntent(hungry.id)
            T.equal(intent.candidate.itemCtx.fullType, "Base.CannedBeans",
                "autonomous food scavenge skips rotten apple and selects safe canned beans")

            local cands = Executor.GetCandidates(hungry.id)
            local lease = { leaseId = "lease-food-1", npcId = hungry.id, sourceRef = cands[1].sourceRef }
            leaseState[hungry.id] = lease
            Executor.Start(lease)
            for _ = 1, 6 do
                nowMs = nowMs + 250
                Executor.Tick(lease)
            end
            nowMs = nowMs + 1000
            Executor.Tick(lease)

            local foundBeans = false
            for _, item in pairs(hungry.inventory.items) do
                if item.type == "Base.CannedBeans" then foundBeans = true end
            end
            T.truthy(foundBeans, "hungry NPC walked to adjacent shelf tile and grabbed beans")
            T.equal(#cont._items, 1, "rotten apple remained untouched in container")
        end

        -- 4. Following companion category scavenging (player toggles categories via ScavengeRuntime).
        do
            grid = {}
            Context.InvalidateCache()
            SafeHouse._list = {
                { getX = function() return 60 end, getY = function() return 60 end,
                  getW = function() return 3 end, getH = function() return 3 end },
            }
            Context.InvalidateCache()

            local owner = {
                _key = "owner:p1",
                getX = function() return 65 end, getY = function() return 65 end, getZ = function() return 0 end,
            }
            PNC.ScavengeRuntime.HandleRequest(owner, {
                action = "set_category", categoryId = "medical", enabled = true,
            })

            local companion = makeNPC("follower-1", 65, 65, "colonist")
            companion._owner = owner
            companion.orderSpec = { kind = "follow" }

            -- SafeHouse container has Bandage (must be blocked by zone guard)
            local safeSq = makeSquare(61, 61, 0)
            addContainerToSquare(safeSq, {
                makeMockItem({ fullType = "Base.Bandage", category = "FirstAid" }),
            })
            -- Public square has Food (must be ignored because food=false) + AlcoholBandage (must grab)
            local streetSq = makeSquare(68, 65, 0)
            addFloorItemToSquare(streetSq, makeMockItem({
                fullType = "Base.Chips", isFood = true, hungChange = -15,
            }))
            addFloorItemToSquare(streetSq, makeMockItem({
                fullType = "Base.AlcoholBandage", category = "FirstAid",
            }))

            local grabbedQueued = Service.TickFollowCompanion(companion, companion._body, owner, nowMs + 20000)
            T.truthy(grabbedQueued, "following companion detected enabled medical category item")
            local fIntent = Service.GetActiveIntent(companion.id)
            T.equal(fIntent.candidate.itemCtx.fullType, "Base.AlcoholBandage",
                "companion picked AlcoholBandage outside safehouse and skipped unselected food")

            local fLease = { leaseId = "lease-fol-1", npcId = companion.id, sourceRef = fIntent.id }
            leaseState[companion.id] = fLease
            Executor.Start(fLease)
            for _ = 1, 5 do
                nowMs = nowMs + 250
                Executor.Tick(fLease)
            end
            nowMs = nowMs + 1000
            Executor.Tick(fLease)
            T.truthy(PNC.Treatment.HasNPCBandage(companion),
                "following companion walked over and picked up AlcoholBandage into inventory")
        end

        -- 5. Dense scale & performance benchmark: 25x25 grid, 200+ sources, 600+ items, 20 concurrent NPCs.
        do
            grid = {}
            Context.InvalidateCache()
            Context.ResetMetrics()
            SafeHouse._list = {
                { getX = function() return 109 end, getY = function() return 109 end,
                  getW = function() return 3 end, getH = function() return 3 end },
            }
            Context.InvalidateCache()

            local sourceCount = 0
            local itemCount = 0
            for y = 100, 124 do
                for x = 100, 124 do
                    local sq = makeSquare(x, y, 0)
                    if ((x + y) % 3) == 0 then
                        local items = {}
                        for k = 1, 3 do
                            local isHit = (x == 114 and y == 111 and k == 2)
                            items[#items + 1] = makeMockItem({
                                fullType = isHit and "Base.CannedSoup" or "Base.Nails",
                                category = isHit and "Food" or "Material",
                                isFood = isHit,
                                hungChange = isHit and -25 or nil,
                                isMaterial = not isHit,
                            })
                            itemCount = itemCount + 1
                        end
                        addContainerToSquare(sq, items)
                        sourceCount = sourceCount + 1
                    end
                end
            end
            T.truthy(sourceCount >= 200, "benchmark created 200+ world containers (" .. tostring(sourceCount) .. ")")
            T.truthy(itemCount >= 600, "benchmark created 600+ world items (" .. tostring(itemCount) .. ")")

            local t0 = os.clock()
            local hits = 0
            for n = 1, 20 do
                local npc = makeNPC("bench-" .. tostring(n), 112, 112, "neutral")
                local cand = Context.FindBestCandidate(npc, {
                    x = 112, y = 112, z = 0, radius = 10,
                    filter = { categories = { food = true } },
                })
                if cand then hits = hits + 1 end
            end
            local elapsedMs = (os.clock() - t0) * 1000
            local metrics = Context.GetMetrics()
            T.equal(hits, 20, "all 20 concurrent NPC scans located the target food item")
            T.truthy(elapsedMs < 100, "20 concurrent dense scans finished under 100ms (got " .. string.format("%.2fms", elapsedMs) .. ")")
            T.truthy(metrics.cacheHits > 0, "bucket source cache produced hits (" .. tostring(metrics.cacheHits) .. ")")
            T.truthy(metrics.earlyExits > 0, "spiral early-exit bounded scan radius (" .. tostring(metrics.earlyExits) .. ")")
            T.truthy(metrics.zoneBlocked > 0, "safehouse squares filtered prior to item inspection")
            print(string.format("[PERF] 20 scans / %d sources / %d items: %.2fms, squares=%d, cacheHits=%d, earlyExits=%d",
                sourceCount, itemCount, elapsedMs, metrics.squaresVisited, metrics.cacheHits, metrics.earlyExits))
        end
    end)

    T.test("world_loot_and_survival", function()
        -- Smoke test for Phase 1 (mobile-only 14d/7d starvation + settlement provision backing)
        -- and Phase 2 (actor-agnostic opportunistic WorldLoot with safe-zone bounds, looter theft
        -- override, physical removal into unified PNC.Inventory, consumption, and capacity checks).
        -- uses shared kernel T
        T.addPackagePaths()

        local worldAgeH = 100.0
        local nowMs = 50000

        getGameTime = function()
            return { getWorldAgeHours = function() return worldAgeH end }
        end

        PNC = PNC or {}
        PNC.Core = {
            Now = function() return nowMs end,
            NowWorldAgeHours = function() return worldAgeH end,
            IsAuthority = function() return true end,
        }
        PNC.NeedsUtils = {
            WorldAgeHours = function() return worldAgeH end,
        }

        -- Load Phase 1 + Phase 2 modules
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Needs/PNC_DeterministicStat.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Needs/PNC_WorldHourNeeds.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Communities/PNC_CommunityMath.lua"))
        T.load(T.path("ProjectHoomans", "server", "PNC/Scavenge/PNC_WorldLoot_Policy.lua"))
        T.load(T.path("ProjectHoomans", "server", "PNC/Scavenge/PNC_WorldLoot_Scanner.lua"))
        T.load(T.path("ProjectHoomans", "server", "PNC/Scavenge/PNC_WorldLoot_Transfer.lua"))
        T.load(T.path("ProjectHoomans", "server", "PNC/Scavenge/PNC_Behavior_Loot.lua"))

        local WorldNeeds = PNC.WorldHourNeeds
        local WorldLoot = PNC.WorldLoot
        local BehaviorLoot = PNC.BehaviorLoot

        -- Mock communities (NPC settlement at 200,200 radius 25) and player settlement (50,50 radius 20)
        local communitySupplies = {
            comm_oak = { food = 15, water = 12 },
        }
        PNC.Communities = {
            GetSupply = function(cid, cat)
                return communitySupplies[cid] and communitySupplies[cid][cat] or 0
            end,
            List = function()
                return {
                    comm_oak = { id = "comm_oak", home = { x = 200, y = 200, z = 0, radius = 25 } },
                }
            end,
        }
        PNC.SettlementRepository = {
            List = function()
                return {
                    base_player = { id = "base_player", x = 50, y = 50, z = 0, radius = 20 },
                }
            end,
        }

        -- 1. Settlement NPC never starves while colony has provision points
        local settler = {
            id = "settler_1", alive = true, communityID = "comm_oak",
            pseudoNeeds = { fedH = 0, drankH = 0 },
        }
        local sSurv = WorldNeeds.EvaluateSurvival(settler, 600)
        T.equal(sSurv.alive, true, "settlement NPC stays alive while colony has supplies")
        T.equal(sSurv.backedBy, "settlement", "settlement NPC is backed by settlement")
        T.equal(settler.alive, true, "settlement NPC record remains alive")

        -- 2. Mobile group draws from compact group.resources before starving
        local mobileGroup = {
            id = "grp_nomads",
            memberIds = { "nomad_1" },
            resources = { food = 1, water = 1 },
        }
        local nomad = {
            id = "nomad_1", alive = true, groupId = "grp_nomads",
            pseudoNeeds = { fedH = 100, drankH = 100 },
        }
        PNC.AbstractGroups = {
            Get = function(gid) return gid == "grp_nomads" and mobileGroup or nil end,
        }
        PNC.Registry = {
            Get = function(id) return id == "nomad_1" and nomad or nil end,
            MarkDirty = function() end,
        }

        -- After 30h, nomad draws 1 food + 1 water from mobileGroup.resources
        local mSurv1 = WorldNeeds.EvaluateSurvival(nomad, 130)
        T.equal(mSurv1.alive, true, "mobile NPC survives by drawing group provisions")
        T.equal(mobileGroup.resources.food, 0, "group food provision point decremented")
        T.equal(mobileGroup.resources.water, 0, "group water provision point decremented")

        -- 3. Mobile group with 0 provisions dies of dehydration at 7 days (168h)
        local mSurvDehyd = WorldNeeds.EvaluateSurvival(nomad, 130 + 180)
        T.equal(mSurvDehyd.alive, false, "mobile NPC with empty provisions dies after 7d without water")
        T.equal(mSurvDehyd.cause, "dehydration", "death cause is dehydration")
        T.equal(nomad.alive, false, "mobile NPC record marked dead on dehydration")

        -- 4. Mobile NPC with water but 0 food dies of starvation at 14 days (336h)
        local starver = {
            id = "nomad_2", alive = true,
            pseudoNeeds = { fedH = 100, drankH = 440 },
        }
        local mSurvStarve = WorldNeeds.EvaluateSurvival(starver, 440)
        T.equal(mSurvStarve.alive, false, "mobile NPC with 0 food dies after 14d")
        T.equal(mSurvStarve.cause, "starvation", "death cause is starvation")

        -- 5. Safe-zone protection: player settlement & NPC settlement block normal followers & AI,
        --    but looter variant override is allowed to steal!
        local follower = {
            id = "fol_1", alive = true, recruited = true, opportunisticLootEnabled = true,
            x = 52, y = 52, z = 0,
        }
        local aiScav = {
            id = "scav_1", alive = true, x = 205, y = 205, z = 0,
        }
        local looter = {
            id = "raider_1", alive = true, lootVariant = "looter", x = 52, y = 52, z = 0,
        }

        local okFolPlayer, zKind1 = WorldLoot.CanLootAt(follower, 52, 52, 0)
        T.equal(okFolPlayer, false, "follower cannot loot inside own player settlement safe zone")
        T.equal(zKind1, "own_settlement", "zoneKind identifies own_settlement for player follower in player colony")

        local okAiNpc, zKind2 = WorldLoot.CanLootAt(aiScav, 205, 205, 0)
        T.equal(okAiNpc, false, "AI scavenger cannot loot inside NPC settlement safe zone")
        T.equal(zKind2, "npc_settlement", "zoneKind identifies npc_settlement")

        local okLooter = WorldLoot.CanLootAt(looter, 52, 52, 0)
        T.equal(okLooter, true, "looter variant override allows stealing inside protected safe zones")

        local okWild = WorldLoot.CanLootAt(follower, 500, 500, 0)
        T.equal(okWild, true, "looting outside safe zones is allowed")

        -- Smart stealing guard: even with allowProtectedZoneTheft=true, a follower can steal
        -- from a rival NPC settlement but NEVER from their own player colony!
        local stealPolicy = { enabled = true, allowProtectedZoneTheft = true }
        local okStealOwn, ownReason = WorldLoot.CanLootAt(follower, 52, 52, 0, stealPolicy)
        T.equal(okStealOwn, false, "follower with allowStealing=ON must NEVER steal from own player colony")
        T.equal(ownReason, "own_settlement", "own-colony block reports own_settlement")
        local okStealRival = WorldLoot.CanLootAt(follower, 205, 205, 0, stealPolicy)
        T.equal(okStealRival, true, "follower with allowStealing=ON CAN steal from rival NPC settlement")

        -- 6. End-to-end physical removal -> unified PNC.Inventory -> eating consumes the item!
        WorldLoot.ResetScannerRuntime()
        local mockItem = {
            fullType = "Base.TinnedBeans",
            category = "food",
            weight = 0.8,
            calories = 350,
            hungerChange = -0.35,
        }
        local mockContainer = {
            _items = { mockItem },
            getItems = function(self) return self._items end,
        }
        local mockSquare = {
            _objects = { { container = mockContainer } },
            getObjects = function(self) return self._objects end,
            getWorldObjects = function() return {} end,
            getDeadBodys = function() return {} end,
        }
        local mockCell = {
            getGridSquare = function(_, sx, sy, sz)
                if sx == 501 and sy == 500 and sz == 0 then return mockSquare end
                return nil
            end,
        }

        local wildScav = {
            id = "wild_scav", alive = true, x = 500, y = 500, z = 0,
            pseudoNeeds = { fedH = 100, drankH = 100 }, -- not hungry yet so item stays in bag
            equipment = { back = { capacity = 12 } },
        }
        local active, status, collected = BehaviorLoot.Tick(wildScav, nowMs, {
            cell = mockCell,
            bypassCooldown = true,
            bypassBudget = true,
        })
        T.equal(active, true, "BehaviorLoot collects nearby item within pickup range")
        T.equal(status, "collected", "status is collected")
        T.equal(#mockContainer._items, 0, "physical item was removed from the world container")
        T.truthy(collected and wildScav.inventory and wildScav.inventory.items[collected.id] ~= nil,
            "looted item was inserted into unified PNC.Inventory (ready for corpse drop or eating)")

        -- Now advance time so wildScav becomes hungry and enacts eating -> item is consumed!
        worldAgeH = 120.0
        local beforeEat = WorldNeeds.GetPseudoNeed(wildScav, "hunger", worldAgeH)
        local ateOk, ateType = WorldNeeds.ConsumePersonalSustenance(wildScav, "hunger", worldAgeH)
        T.equal(ateOk, true, "NPC consumes looted food from unified PNC.Inventory")
        T.equal(ateType, "Base.TinnedBeans", "consumed item matches looted food")
        T.equal(wildScav.inventory.items[collected.id], nil, "consumed item is removed from PNC.Inventory")
        local afterEat = WorldNeeds.GetPseudoNeed(wildScav, "hunger", worldAgeH)
        T.truthy(afterEat < beforeEat, "consuming looted food reduces world-hour hunger")

        -- 7. Capacity check: full backpack prevents further looting
        local fullNpc = {
            id = "full_npc", alive = true, x = 500, y = 500, z = 0,
            inventory = {
                rootMaxWeight = 2.0,
                items = {
                    heavy1 = { id = "heavy1", fullType = "Base.Log", weight = 2.0 },
                },
            },
        }
        T.equal(WorldLoot.GetRemainingCapacity(fullNpc), 0, "full NPC reports 0 remaining capacity")

        -- 8. CompactGroupLootOnAbstract folds excess looted food into group provisions
        local compGroup = { id = "g_comp", memberIds = { "wild_scav" }, resources = { food = 0, water = 0 } }
        wildScav.inventory.items = {
            f1 = { id = "f1", fullType = "Base.Apple", category = "food", looted = true },
            f2 = { id = "f2", fullType = "Base.Apple", category = "food", looted = true },
            f3 = { id = "f3", fullType = "Base.Apple", category = "food", looted = true },
        }
        local foldedFood = WorldLoot.CompactGroupLootOnAbstract(wildScav, compGroup, 1)
        T.equal(foldedFood, 2, "excess looted food descriptors fold into group provisions")
        T.equal(compGroup.resources.food, 2, "group.resources.food receives folded provision points")

        -- 9. Safe-zone theft witness alert, pickup cue, Dialogue load & ActorReference pronouns
        local Catalog = require "PNC/ConvoEngine/Dialogue/ResponseCatalog"
        local diag = require("tests.dialogue_test_loader").loadAll()
        T.equal(#(diag.errors or {}), 0,
            "Dialogue packs must load with zero errors: " .. table.concat(diag.errors or {}, "; "))
        local lootPool = Catalog.Get("semantic.social.world_loot")
        T.truthy(lootPool and type(lootPool.variants) == "table" and #lootPool.variants >= 3,
            "semantic.social.world_loot pool must contain pickup, pack_full, sustenance, and theft lines")

        local theftEvents = {}
        local perfCues = {}
        local emittedDialogueBeats = {}
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Events = {
            emit = function(ev, p) theftEvents[#theftEvents + 1] = { event = ev, payload = p } end,
        }
        PNC.ConvoEngine = {
            SpeechPerformance = {
                Perform = function(rec, spec) perfCues[#perfCues + 1] = { id = rec.id, anim = spec.anim } end,
            },
            DialogueBeats = {
                RegisterHook = function() end,
                Emit = function(ev, payload)
                    emittedDialogueBeats[#emittedDialogueBeats + 1] = { eventName = ev, payload = payload }
                    return true
                end,
            },
        }
        T.load(T.path("ProjectHoomans", "shared", "PNC/ConvoEngine/PNC_ActorReference.lua"))
        T.load(T.path("ProjectHoomans", "server", "PNC/ConvoEngine/Beats/PNC_SemanticBeats_WorldLoot.lua"))

        looter.name = "Vex Morgan"
        looter.isFemale = true
        local guardColonist = {
            id = "guard_1", name = "Marcus", alive = true, recruited = true, x = 54, y = 52, z = 0,
        }
        PNC.Registry.ForEach = function(fn) fn(guardColonist) end
        local stolenItem = { fullType = "Base.WaterBottleFull", category = "water", weight = 0.7 }
        local baseContainer = { _items = { stolenItem }, getItems = function(self) return self._items end }
        local okSteal = WorldLoot.CollectTarget(looter, {
            kind = "container", x = 52, y = 52, z = 0,
            item = stolenItem, container = baseContainer,
            fullType = stolenItem.fullType, category = "water", weight = 0.7,
            targetKey = "cont:52:52:0:1:1",
        }, nowMs)
        T.equal(okSteal, true, "looter steals item from inside player settlement")
        T.equal(#theftEvents, 1, "safe-zone theft emits WORLD_LOOT_PROTECTED_THEFT event")
        T.equal(theftEvents[1].event, "WORLD_LOOT_PROTECTED_THEFT", "theft event name matches")
        T.equal(guardColonist.runtime and guardColonist.runtime.theftAlertTargetId, "raider_1",
            "nearby settlement guard witnesses theft and flags thief")
        -- 9b. BehaviorLoot plays scavenge.loot* animation scene BEFORE collecting when live zombie + AnimationScenes exist
        local animRequests = {}
        PNC.AnimationScenes = {
            Request = function(rec, body, sceneId, opts)
                animRequests[#animRequests + 1] = { npcId = rec.id, sceneId = sceneId, opts = opts }
                return true
            end,
        }
        local animNpc = {
            id = "anim_npc_1", alive = true, x = 10, y = 10, z = 0,
            opportunisticLootEnabled = true,
            inventory = { rootMaxWeight = 10, items = {}, containers = { root = { maxWeight = 10, items = {} } } },
            runtime = {},
        }
        local animBody = { getX = function() return 10.5 end, getY = function() return 10.5 end, faceLocation = function() end }
        local origGetLive = PNC.Registry.GetLiveZombie
        PNC.Registry.GetLiveZombie = function(id) return id == "anim_npc_1" and animBody or (origGetLive and origGetLive(id)) end
        local fridgeItem = { fullType = "Base.Apple", category = "food", weight = 0.2, displayName = "Apple" }
        local wrenchItem = { fullType = "Base.Wrench", category = "tools", weight = 1.0, displayName = "Wrench" }
        local fridgeCont = { type = "fridge", _items = { fridgeItem, wrenchItem }, getItems = function(self) return self._items end }
        local mockCell = {
            getGridSquare = function(_, sx, sy, sz)
                if sx == 11 and sy == 10 and sz == 0 then
                    return {
                        getObjects = function() return { { container = fridgeCont } } end,
                        getWorldObjects = function() return {} end,
                        getDeadBodys = function() return {} end,
                    }
                end
                return nil
            end,
        }
        BehaviorLoot.AssignContainerOrder(animNpc, { x = 11, y = 10, z = 0, containerType = "fridge", containerName = "Fridge" }, nowMs)
        local foodOnlyPolicy = { enabled = true, categories = { food = true, tools = false }, preferences = { containers = true } }
        local act1, st1 = BehaviorLoot.Tick(animNpc, nowMs, { policy = foodOnlyPolicy, cell = mockCell })
        T.equal(act1, true, "first tick at fridge enters interacting animation state")
        T.equal(st1, "interacting", "status is interacting before pickup")
        T.equal(#animRequests, 1, "requested scavenge animation scene before transfer")
        T.equal(animRequests[1].sceneId, "scavenge.loot_high", "fridge uses scavenge.loot_high scene")
        T.equal(#fridgeCont._items, 2, "item not yet removed until animation completes")
        local act2, st2 = BehaviorLoot.Tick(animNpc, nowMs + 700, { policy = foodOnlyPolicy, cell = mockCell })
        T.equal(act2, true, "second tick after 650ms completes pickup")
        T.equal(st2, "collected", "item collected after animation completes")
        T.equal(#fridgeCont._items, 1, "only food item taken; wrench left behind by ScavengePolicy")
        T.equal(fridgeCont._items[1].fullType, "Base.Wrench", "unchecked tool category untouched")
        T.equal(WorldLoot.MatchesFilterOrPolicy(wrenchItem, "tools", foodOnlyPolicy), true, "explicit filter overrides unchecked ScavengePolicy category")
        T.equal(WorldLoot.MatchesFilterOrPolicy(wrenchItem, "all", foodOnlyPolicy), false, "generic filter respects ScavengePolicy checks")
        PNC.Registry.GetLiveZombie = origGetLive
        T.truthy(#emittedDialogueBeats >= 1 and emittedDialogueBeats[1].eventName == "ambient.world_loot_theft",
            "safe-zone theft emits semantic ambient.world_loot_theft beat")
        local theftTokens = emittedDialogueBeats[1].payload.tokens
        T.equal(theftTokens["listener.name"], "thief", "unknown looter does not bleed proper name")
        T.equal(theftTokens["target.he_she"], "she", "ActorReference resolves female subject pronoun")
        T.equal(theftTokens["target.him_her"], "her", "ActorReference resolves female object pronoun")
        T.equal(theftTokens["target.his_her"], "her", "ActorReference resolves female possessive pronoun")
        T.equal(theftTokens["slot.item"], "water bottle full", "item name is humanized for dialogue")

        -- 10. MarketSense-aware "just found" variants (treat, high-value jackpot, quality, container source)
        local Beats = PNC.ConvoEngine.DialogueBeats
        local iceCtx = Beats.DescribeLootContext(
            { fullType = "Base.Icecream", displayName = "Ice Cream", category = "food", price = 18 },
            { fullType = "Base.Icecream", category = "food" },
            { kind = "container", container = { type = "freezer" } }
        )
        T.equal(iceCtx.role, "loot_found_treat", "ice cream selects excited treat discovery role")
        T.equal(iceCtx.tokens["slot.item"], "ice cream", "display name preserved for treat")
        T.equal(iceCtx.tokens["slot.source"], "in the freezer", "container type maps to natural source phrase")

        local jackpotCtx = Beats.DescribeLootContext(
            { fullType = "Base.Katana", displayName = "Katana", category = "weapons", price = 250, condition = 0.95 },
            { fullType = "Base.Katana", category = "weapons" },
            { kind = "container", container = { type = "shelves" } }
        )
        T.equal(jackpotCtx.role, "loot_found_jackpot", "MarketSense high price selects jackpot discovery role")
        T.equal(jackpotCtx.tokens["slot.source"], "on the shelf", "shelves map to 'on the shelf'")

        local wornCtx = Beats.DescribeLootContext(
            { fullType = "Base.BaseballBat", displayName = "Baseball Bat", category = "weapons", price = 25, condition = 0.20 },
            { fullType = "Base.BaseballBat", category = "weapons" },
            { kind = "floor" }
        )
        T.equal(wornCtx.role, "loot_found_worn", "low-condition weapon selects worn discovery role")
        T.equal(wornCtx.tokens["slot.source"], "on the floor", "floor target maps to 'on the floor'")

        -- 11. Unseen looter stealing inside protected safe zone emits ambient.world_loot_steal_solo
        PNC.Registry.ForEach = function() end -- no witnesses nearby
        local soloBefore = #emittedDialogueBeats
        local soloItem = { fullType = "Base.CannedCorn", displayName = "Canned Corn", category = "food", price = 20, weight = 0.6 }
        local soloCont = { _items = { soloItem }, type = "shelves", getItems = function(self) return self._items end }
        local okSoloSteal = WorldLoot.CollectTarget(looter, {
            kind = "container", x = 52, y = 52, z = 0,
            item = soloItem, container = soloCont,
            fullType = soloItem.fullType, category = "food", weight = 0.6,
            targetKey = "cont:52:52:0:2:1",
        }, nowMs)
        T.equal(okSoloSteal, true, "unseen looter steals inside player settlement")
        T.equal(emittedDialogueBeats[soloBefore + 1].eventName, "ambient.world_loot_steal_solo",
            "unseen safe-zone theft emits ambient.world_loot_steal_solo")
        T.equal(emittedDialogueBeats[soloBefore + 1].payload.openRole, "loot_steal_sneaky",
            "normal-value unseen theft uses loot_steal_sneaky role")

        -- 12. ScavengeRuntime 'loot_container' dispatches unified container order + ack beat
        T.load(T.path("ProjectHoomans", "server", "PNC/Scavenge/PNC_ScavengeRuntime.lua"))
        local Runtime = PNC.ScavengeRuntime
        local follower = {
            id = "follower_squad_1", name = "Bess", alive = true, recruited = true,
            presenceState = "live", x = 12, y = 10, z = 0,
            ownerUsername = "psychopatz",
            orderSpec = { kind = "follow", ownerUsername = "psychopatz" },
            inventory = { rootMaxWeight = 10, items = {}, containers = { root = { maxWeight = 10, items = {} } } },
            runtime = {},
        }
        PNC.Registry.ForEach = function(fn) fn(follower) end
        local mockPlayer = {
            getUsername = function() return "psychopatz" end,
            getOnlineID = function() return 1 end,
        }
        local ackBefore = #emittedDialogueBeats
        local okDisp, dispReason, dispPayload = Runtime.HandleRequest(mockPlayer, {
            action = "loot_container",
            x = 11, y = 10, z = 0,
            containerType = "freezer",
            containerName = "Freezer",
        })
        T.equal(okDisp, true, "loot_container request succeeds for nearby follower")
        T.equal(dispReason, "squad_loot_dispatched", "returns squad_loot_dispatched reason")
        T.equal(dispPayload.assignedCount, 1, "assigns 1 nearby following companion")
        T.truthy(follower.runtime.lootContainerOrder ~= nil, "follower receives unified lootContainerOrder")
        T.equal(follower.runtime.lootContainerOrder.containerType, "freezer", "containerType preserved on order")
        T.equal(#emittedDialogueBeats, ackBefore, "ack beat deferred until BehaviorLoot.Tick verifies matching items")

        local freezerItem = { fullType = "Base.Steak", displayName = "Steak", category = "food", weight = 0.5 }
        local freezerCont = {
            type = "freezer",
            _items = { freezerItem },
            getType = function(self) return self.type end,
            getItems = function(self) return self._items end,
            isExplored = function() return true end,
        }
        local freezerSq = {
            getObjects = function() return { { getContainer = function() return freezerCont end } } end,
            getWorldObjects = function() return {} end,
            getDeadBodys = function() return {} end,
        }
        local orderCell = {
            getGridSquare = function(_, x, y, z)
                if x == 11 and y == 10 and z == 0 then return freezerSq end
                return nil
            end,
        }
        local activeOrder, orderState = PNC.BehaviorLoot.Tick(follower, nowMs + 100, {
            cell = orderCell,
            ownerPlayer = mockPlayer,
            policy = { enabled = true, categories = { food = true }, preferences = { containers = true } },
            moveFn = function() end,
        })
        T.equal(activeOrder, true, "BehaviorLoot.Tick activates on matching freezer order")
        T.equal(emittedDialogueBeats[ackBefore + 1].eventName, "ambient.world_loot_order_ack",
            "dispatches companion acknowledgement dialogue beat once matching item is found")
        T.equal(emittedDialogueBeats[ackBefore + 1].payload.tokens["slot.source"], "in the freezer",
            "ack beat carries dynamic container name")
        T.equal(emittedDialogueBeats[ackBefore + 1].payload.tokens["slot.container"], "freezer",
            "ack beat carries container label token")

        -- 13. WorldItemCategories.FormatSummary dynamic category list formatting
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/WorldItems/PNC_WorldItemCategories.lua"))
        local Cats = PNC.WorldItemCategories
        local s0, c0 = Cats.FormatSummary({})
        T.equal(s0, nil, "0 categories returns nil summary")
        T.equal(c0, 0)
        local s1, c1 = Cats.FormatSummary({ food = true })
        T.equal(s1, "food", "1 category formats cleanly")
        T.equal(c1, 1)
        local s2, c2 = Cats.FormatSummary({ food = true, water = true })
        T.equal(s2, "food and water and drinks", "2 categories join with 'and'")
        T.equal(c2, 2)
        local s3, c3 = Cats.FormatSummary({ food = true, water = true, medical = true })
        T.equal(s3, "food, water and drinks, and medical supplies", "3+ categories use natural speech labels + Oxford comma")
        T.equal(c3, 3)
        local sAll, cAll = Cats.FormatSummary(Cats.Defaults(true))
        T.equal(sAll, nil, "all categories enabled falls back to generic nil summary")
        T.equal(cAll, #Cats.ORDER)

        -- 14. container_empty vs no_usable_items + per-orderId deduplication across squad
        local follower2 = {
            id = "follower_squad_2", name = "Curt", alive = true, recruited = true,
            presenceState = "live", x = 12, y = 11, z = 0,
            ownerUsername = "psychopatz",
            orderSpec = { kind = "follow", ownerUsername = "psychopatz" },
            inventory = { rootMaxWeight = 10, items = {}, containers = { root = { maxWeight = 10, items = {} } } },
            runtime = {},
        }
        follower.runtime = {}
        PNC.Registry.ForEach = function(fn) fn(follower); fn(follower2) end

        -- 14a. Literally empty cupboard (0 items) -> container_empty, emitted once for the squad
        local emptyCont = {
            type = "counter", _items = {},
            getType = function(self) return self.type end,
            getItems = function(self) return self._items end,
            isExplored = function() return true end,
        }
        local emptySq = {
            getObjects = function() return { { getContainer = function() return emptyCont end } } end,
            getWorldObjects = function() return {} end,
            getDeadBodys = function() return {} end,
        }
        local emptyCell = {
            getGridSquare = function(_, x, y, z)
                if x == 14 and y == 10 and z == 0 then return emptySq end
                return nil
            end,
        }
        nowMs = nowMs + 5000
        Runtime.HandleRequest(mockPlayer, {
            action = "loot_container", x = 14, y = 10, z = 0,
            containerType = "counter", containerName = "Cupboard",
        })
        local emptyBefore = #emittedDialogueBeats
        local okE1, rE1 = PNC.BehaviorLoot.Tick(follower, nowMs + 50, {
            cell = emptyCell, ownerPlayer = mockPlayer,
            policy = { enabled = true, categories = { food = true }, preferences = { containers = true } },
        })
        local okE2, rE2 = PNC.BehaviorLoot.Tick(follower2, nowMs + 60, {
            cell = emptyCell, ownerPlayer = mockPlayer,
            policy = { enabled = true, categories = { food = true }, preferences = { containers = true } },
        })
        T.equal(okE1, false)
        T.equal(rE1, "container_empty", "empty container returns container_empty")
        T.equal(okE2, false)
        T.equal(rE2, "container_empty")
        T.equal(#emittedDialogueBeats - emptyBefore, 1, "empty-container beat deduplicated across squad")
        T.equal(emittedDialogueBeats[emptyBefore + 1].eventName, "ambient.world_loot_container_empty",
            "emits ambient.world_loot_container_empty beat")
        T.equal(emittedDialogueBeats[emptyBefore + 1].payload.tokens["slot.container"], "cupboard")

        -- 14b. Cupboard with knives/utensils when only food is checked -> no_usable_items, emitted once
        local unusableItem = { fullType = "Base.ButterKnife", displayName = "Butter Knife", category = "weapons", weight = 0.2 }
        local unusableCont = {
            type = "counter", _items = { unusableItem },
            getType = function(self) return self.type end,
            getItems = function(self) return self._items end,
            isExplored = function() return true end,
        }
        local unusableSq = {
            getObjects = function() return { { getContainer = function() return unusableCont end } } end,
            getWorldObjects = function() return {} end,
            getDeadBodys = function() return {} end,
        }
        local unusableCell = {
            getGridSquare = function(_, x, y, z)
                if x == 15 and y == 10 and z == 0 then return unusableSq end
                return nil
            end,
        }
        nowMs = nowMs + 5000
        Runtime.HandleRequest(mockPlayer, {
            action = "loot_container", x = 15, y = 10, z = 0,
            containerType = "counter", containerName = "Cupboard",
        })
        local noUsableBefore = #emittedDialogueBeats
        local okU1, rU1 = PNC.BehaviorLoot.Tick(follower, nowMs + 50, {
            cell = unusableCell, ownerPlayer = mockPlayer,
            policy = { enabled = true, categories = { food = true }, preferences = { containers = true } },
        })
        local okU2, rU2 = PNC.BehaviorLoot.Tick(follower2, nowMs + 60, {
            cell = unusableCell, ownerPlayer = mockPlayer,
            policy = { enabled = true, categories = { food = true }, preferences = { containers = true } },
        })
        T.equal(okU1, false)
        T.equal(rU1, "no_usable_items", "non-matching container returns no_usable_items")
        T.equal(okU2, false)
        T.equal(rU2, "no_usable_items")
        T.equal(#emittedDialogueBeats - noUsableBefore, 1, "no-usable-items beat deduplicated across squad")
        T.equal(emittedDialogueBeats[noUsableBefore + 1].eventName, "ambient.world_loot_container_no_usable",
            "emits ambient.world_loot_container_no_usable beat")
        T.equal(emittedDialogueBeats[noUsableBefore + 1].payload.tokens["slot.categories"], "food")

        -- 15. Opportunistic ScanNearbyTarget fills unexplored multi-container furniture (fridge + freezer)
        --     for BOTH player followers and AI-owned scavengers
        WorldLoot.ResetScannerRuntime()
        local origItemPicker = ItemPicker
        local fillCalls = 0
        local spawnedApple = { fullType = "Base.Apple", displayName = "Apple", category = "food", weight = 0.2 }
        local topFridge = {
            type = "fridge", _explored = false, _items = {},
            getType = function(self) return self.type end,
            isExplored = function(self) return self._explored end,
            setExplored = function(self, v) self._explored = v end,
            getItems = function(self) return self._items end,
        }
        local bottomFreezer = {
            type = "freezer", _explored = false, _items = {},
            getType = function(self) return self.type end,
            isExplored = function(self) return self._explored end,
            setExplored = function(self, v) self._explored = v end,
            getItems = function(self) return self._items end,
        }
        ItemPicker = {
            fillContainer = function(cont)
                fillCalls = fillCalls + 1
                if cont == bottomFreezer then
                    cont._items = { spawnedApple }
                end
            end,
        }
        local multiObj = {
            getContainerCount = function() return 2 end,
            getContainerByIndex = function(_, idx) return idx == 0 and topFridge or bottomFreezer end,
        }
        local multiSq = {
            getObjects = function() return { multiObj } end,
            getWorldObjects = function() return {} end,
            getDeadBodys = function() return {} end,
        }
        local multiCell = {
            getGridSquare = function(_, x, y, z)
                if x == 510 and y == 510 and z == 0 then return multiSq end
                return nil
            end,
        }
        local aiScav = {
            id = "ai_scav_multi_1", alive = true, recruited = false,
            x = 508, y = 510, z = 0,
            inventory = { rootMaxWeight = 10, items = {}, containers = { root = { maxWeight = 10, items = {} } } },
            runtime = {},
        }
        -- First scan fills topFridge (capped at 1 fill per scan to prevent frame stutters);
        -- second scan fills bottomFreezer and discovers the apple.
        WorldLoot.ScanNearbyTarget(aiScav, nowMs + 900, {
            cell = multiCell,
            bypassCooldown = true,
            bypassBudget = true,
            radius = 12,
        })
        local foundMulti, reasonMulti = WorldLoot.ScanNearbyTarget(aiScav, nowMs + 1000, {
            cell = multiCell,
            bypassCooldown = true,
            bypassBudget = true,
            radius = 12,
        })
        T.truthy(foundMulti ~= nil, "AI scavenger finds item inside unexplored second sub-container (freezer): " .. tostring(reasonMulti))
        T.equal(foundMulti.fullType, "Base.Apple")
        T.equal(foundMulti.containerType, "freezer")
        T.truthy(fillCalls >= 2, "ItemPicker.fillContainer populated both unexplored sub-containers")

        -- Release AI claim and verify a player-owned follower also finds it via the same shared scanner
        WorldLoot.ReleaseClaim(foundMulti.targetKey, aiScav.id)
        local wildFollower = {
            id = "follower_wild_1", alive = true, recruited = true,
            x = 509, y = 510, z = 0,
            inventory = { rootMaxWeight = 10, items = {}, containers = { root = { maxWeight = 10, items = {} } } },
            runtime = {},
        }
        local foundFol, reasonFol = WorldLoot.ScanNearbyTarget(wildFollower, nowMs + 1100, {
            cell = multiCell,
            ownerPlayer = mockPlayer,
            policy = { enabled = true, categories = { food = true }, preferences = { containers = true } },
            bypassCooldown = true,
            bypassBudget = true,
            radius = 6,
        })
        T.truthy(foundFol ~= nil, "player follower finds item in multi-container freezer via shared scanner: " .. tostring(reasonFol))
        T.equal(foundFol.fullType, "Base.Apple")
        ItemPicker = origItemPicker

        -- 16. O(1) cached capacity (root remainingWeight + equipped backpack headroom)
        local cachedRec = {
            id = "cached_cap_npc", alive = true, recruited = true,
            inventory = {
                remainingWeight = 3.5,
                equippedBagCapacity = 18.0,
                equippedBagUsedWeight = 12.0,
                itemCount = 4,
            },
        }
        local remCached, cntCached = WorldLoot.GetRemainingCapacity(cachedRec)
        T.equal(remCached, 9.5, "O(1) cached capacity sums root remainingWeight + free backpack space")
        T.equal(cntCached, 4)

        -- 17. Heavy matching item returns inventory_full (not no_usable_items) & delegates to teammate
        local heavyFood = { fullType = "Base.Watermelon", displayName = "Watermelon", category = "food", weight = 4.0 }
        local heavyCont = {
            type = "fridge", _items = { heavyFood },
            getType = function(self) return self.type end,
            getItems = function(self) return self._items end,
            isExplored = function() return true end,
        }
        local heavySq = {
            getObjects = function() return { { getContainer = function() return heavyCont end } } end,
            getWorldObjects = function() return {} end,
            getDeadBodys = function() return {} end,
        }
        local heavyCell = {
            getGridSquare = function(_, x, y, z)
                if x == 16 and y == 10 and z == 0 then return heavySq end
                return nil
            end,
        }
        local nearlyFullNpc = {
            id = "follower_nearly_full", name = "Bess", alive = true, recruited = true,
            presenceState = "live", x = 15, y = 10, z = 0,
            ownerUsername = "psychopatz",
            orderSpec = { kind = "follow", ownerUsername = "psychopatz" },
            inventory = { remainingWeight = 1.0, equippedBagCapacity = 0, equippedBagUsedWeight = 0, itemCount = 8 },
            runtime = {},
        }
        local roomyNpc = {
            id = "follower_roomy", name = "Armand", alive = true, recruited = true,
            presenceState = "live", x = 15, y = 11, z = 0,
            ownerUsername = "psychopatz",
            orderSpec = { kind = "follow", ownerUsername = "psychopatz" },
            inventory = { remainingWeight = 12.0, equippedBagCapacity = 10.0, equippedBagUsedWeight = 2.0, itemCount = 1 },
            runtime = {},
        }
        PNC.Registry.ForEach = function(fn) fn(nearlyFullNpc); fn(roomyNpc) end

        nowMs = nowMs + 5000
        PNC.BehaviorLoot.AssignContainerOrder(nearlyFullNpc, {
            orderId = "delegation_test_1",
            x = 16, y = 10, z = 0,
            containerType = "fridge", containerName = "Fridge",
        }, nowMs)
        local delBefore = #emittedDialogueBeats
        local okDel, rDel = PNC.BehaviorLoot.Tick(nearlyFullNpc, nowMs + 50, {
            cell = heavyCell, ownerPlayer = mockPlayer,
            policy = { enabled = true, categories = { food = true }, preferences = { containers = true } },
        })
        T.equal(okDel, false)
        T.equal(rDel, "inventory_full", "heavy matching item reports inventory_full instead of no_usable_items")
        T.truthy(roomyNpc.runtime.lootContainerOrder ~= nil, "container order delegated to squadmate with free space")
        T.equal(roomyNpc.runtime.lootContainerOrder.containerType, "fridge")
        T.equal(emittedDialogueBeats[delBefore + 1].eventName, "ambient.world_loot_pack_full_delegate",
            "emits ambient.world_loot_pack_full_delegate when handing off to squadmate")
        T.equal(emittedDialogueBeats[delBefore + 1].payload.tokens["target.name"], "Armand")

        -- 18. All-full squad on loot_container dispatch emits a single pack_full beat and returns squad_inventory_full
        local fullNpc1 = {
            id = "follower_full_1", name = "Curt", alive = true, recruited = true,
            presenceState = "live", x = 16, y = 11, z = 0,
            ownerUsername = "psychopatz",
            orderSpec = { kind = "follow", ownerUsername = "psychopatz" },
            inventory = { remainingWeight = 0.0, equippedBagCapacity = 0, equippedBagUsedWeight = 0, itemCount = 10 },
            runtime = {},
        }
        local fullNpc2 = {
            id = "follower_full_2", name = "Nettie", alive = true, recruited = true,
            presenceState = "live", x = 20, y = 15, z = 0,
            ownerUsername = "psychopatz",
            orderSpec = { kind = "follow", ownerUsername = "psychopatz" },
            inventory = { remainingWeight = 0.05, equippedBagCapacity = 0, equippedBagUsedWeight = 0, itemCount = 10 },
            runtime = {},
        }
        PNC.Registry.ForEach = function(fn) fn(fullNpc1); fn(fullNpc2) end
        local allFullBefore = #emittedDialogueBeats
        nowMs = nowMs + 5000
        local okAllFull, reasonAllFull = Runtime.HandleRequest(mockPlayer, {
            action = "loot_container", x = 16, y = 10, z = 0,
            containerType = "fridge", containerName = "Fridge",
        })
        T.equal(okAllFull, false)
        T.equal(reasonAllFull, "squad_inventory_full", "returns squad_inventory_full when every follower is full")
        T.equal(#emittedDialogueBeats - allFullBefore, 1, "emits a single deduped pack_full beat from closest follower")
        T.equal(emittedDialogueBeats[allFullBefore + 1].eventName, "ambient.world_loot_pack_full")
        T.equal(emittedDialogueBeats[allFullBefore + 1].payload.anchor.id, "follower_full_1")

        -- 19. GrammarJoin.FormatDemonstrative handles plural vs singular containers ("these shelves" vs "this fridge")
        T.load(T.path("ProjectHoomans", "shared", "PNC/ConvoEngine/GrammarJoin.lua"))
        local Gram = PNC.ConvoEngine.GrammarJoin
        T.equal(Gram.FormatDemonstrative("shelves"), "these shelves", "plural container uses 'these'")
        T.equal(Gram.FormatDemonstrative("metal shelves"), "these metal shelves", "multi-word plural container uses 'these'")
        T.equal(Gram.FormatDemonstrative("fridge"), "this fridge", "singular container uses 'this'")
        T.equal(Gram.FormatDemonstrative("cupboard"), "this cupboard", "singular cupboard uses 'this'")

        -- 20. ScavengeRuntime loot_container returns authoritative merged per-colonist categories
        PNC.ScavengePolicy.SetNpcCategories("follower_roomy", {
            food = true, water = true, medical = true, weapons = true, ammo = true, tools = true,
        })
        PNC.Registry.ForEach = function(fn) fn(roomyNpc) end
        local okMultiCat, _, multiCatPayload = Runtime.HandleRequest(mockPlayer, {
            action = "loot_container", x = 16, y = 10, z = 0,
            containerType = "shelves", containerName = "Shelves",
        })
        T.equal(okMultiCat, true)
        T.truthy(type(multiCatPayload.categories) == "table", "loot_container returns merged squad categories")
        T.equal(Cats.FormatSummary(multiCatPayload.categories), "food, water and drinks, medical supplies, weapons, ammo, and tools",
            "merged squad categories match Armand's 6 enabled checkboxes")

        -- 21. PsychopatzCore.PlayerProximity: MP owner resolution, player-bubble gating, and MP removal sync
        require "PsychopatzCore/World/PC_PlayerProximity"
        local Prox = PsychopatzCore.PlayerProximity
        T.truthy(type(Prox) == "table", "PsychopatzCore.PlayerProximity loaded")

        local origIsServer = isServer
        local origGetOnlinePlayers = getOnlinePlayers
        local origSendRemove = sendRemoveItemFromContainer

        local mpPlayerA = {
            getOnlineID = function() return 101 end,
            getUsername = function() return "alice" end,
            getX = function() return 500 end,
            getY = function() return 500 end,
            getZ = function() return 0 end,
        }
        local mpPlayerB = {
            getOnlineID = function() return 202 end,
            getUsername = function() return "bob" end,
            getX = function() return 600 end,
            getY = function() return 600 end,
            getZ = function() return 0 end,
        }
        isServer = function() return true end
        getOnlinePlayers = function()
            local list = { mpPlayerA, mpPlayerB }
            return {
                size = function() return #list end,
                get = function(_, idx) return list[idx + 1] end,
            }
        end

        local resolvedB = Prox.ResolveOwnerPlayer({ ownerOnlineID = 202, ownerUsername = "bob" })
        T.equal(resolvedB, mpPlayerB, "MP ResolveOwnerPlayer matches Bob by onlineID")
        local resolvedA = Prox.ResolveOwnerPlayer({ orderSpec = { ownerUsername = "alice" } })
        T.equal(resolvedA, mpPlayerA, "MP ResolveOwnerPlayer matches Alice by username")

        -- Player-bubble gating for passive ScanNearbyTarget (both AI-owned and player-owned)
        local farAi = {
            id = "far_ai_1", alive = true, recruited = false,
            x = 508, y = 510, z = 0,
            inventory = { remainingWeight = 10, equippedBagCapacity = 0, equippedBagUsedWeight = 0, itemCount = 0 },
            runtime = { nearestPlayerDistSq = 35 * 35 },
        }
        local resFarAi, reasonFarAi = WorldLoot.ScanNearbyTarget(farAi, nowMs + 2000, {
            cell = multiCell, bypassCooldown = true, bypassBudget = true,
        })
        T.equal(resFarAi, nil)
        T.equal(reasonFarAi, "outside_player_bubble", "AI NPC outside 22-tile player bubble skips physical world scan")

        local farFollower = {
            id = "far_fol_1", alive = true, recruited = true,
            x = 508, y = 510, z = 0,
            inventory = { remainingWeight = 10, equippedBagCapacity = 0, equippedBagUsedWeight = 0, itemCount = 0 },
            runtime = { nearestPlayerDistSq = 30 * 30 },
        }
        local resFarFol, reasonFarFol = WorldLoot.ScanNearbyTarget(farFollower, nowMs + 2100, {
            cell = multiCell, ownerPlayer = mpPlayerA,
            policy = { enabled = true, categories = { food = true }, preferences = { containers = true } },
            bypassCooldown = true, bypassBudget = true,
        })
        T.equal(resFarFol, nil)
        T.equal(reasonFarFol, "outside_player_bubble", "player-owned colonist outside 22-tile bubble skips passive scan")

        WorldLoot.ResetScannerRuntime()
        -- Inside bubble (<= 22 tiles) proceeds normally
        farFollower.runtime.nearestPlayerDistSq = 10 * 10
        local insideTarget, insideReason = WorldLoot.ScanNearbyTarget(farFollower, nowMs + 2200, {
            cell = multiCell, ownerPlayer = mpPlayerA,
            policy = { enabled = true, categories = { food = true }, preferences = { containers = true } },
            bypassCooldown = true, bypassBudget = true,
        })
        T.truthy(insideTarget ~= nil, "NPC inside 22-tile player bubble scans normally: " .. tostring(insideReason))

        -- MP removal sync (container + floor)
        local sentContRemovals = 0
        sendRemoveItemFromContainer = function() sentContRemovals = sentContRemovals + 1 end
        local mpItem = { fullType = "Base.Apple", displayName = "Apple", category = "food", weight = 0.2 }
        local mpCont = {
            Remove = function() end,
            setDrawDirty = function() end,
        }
        WorldLoot.CollectTarget(farFollower, {
            kind = "container", x = 510, y = 510, z = 0,
            item = mpItem, container = mpCont,
            fullType = mpItem.fullType, category = "food", weight = 0.2,
            targetKey = "cont:mp:sync:1",
        }, nowMs + 2300, { enabled = true, categories = { food = true } })
        T.equal(sentContRemovals, 1, "MP server syncs container removal via sendRemoveItemFromContainer")

        local floorTransmitted = 0
        local mpFloorObj = {
            removeFromWorld = function() end,
            removeFromSquare = function() end,
            transmitRemoveItemFromSquare = function() floorTransmitted = floorTransmitted + 1 end,
        }
        WorldLoot.CollectTarget(farFollower, {
            kind = "floor", x = 510, y = 510, z = 0,
            item = mpItem, worldObject = mpFloorObj,
            fullType = mpItem.fullType, category = "food", weight = 0.2,
            targetKey = "floor:mp:sync:1",
        }, nowMs + 2400, { enabled = true, categories = { food = true } })
        T.equal(floorTransmitted, 1, "MP server syncs floor removal via transmitRemoveItemFromSquare")

        isServer = origIsServer
        getOnlinePlayers = origGetOnlinePlayers
        sendRemoveItemFromContainer = origSendRemove

        -- 22. Complete MarketSense tag classification (VHS Entertainment, Ammo, Beverage, Electronics, etc.)
        local origMS = MarketSense
        MarketSense = {
            GetTags = function(ft)
                if ft == "Base.VHS_Retail" then
                    return { primary = "MiscEntertainment", category = "Misc", expandedTags = { "MiscEntertainment", "Misc" } }
                elseif ft == "Base.Bullets9mmBox" then
                    return { primary = "AmmoBox", category = "Weapon", expandedTags = { "AmmoBox", "Ammo", "Weapon" } }
                elseif ft == "Base.Pop" then
                    return { primary = "BeverageSoda", category = "Food", expandedTags = { "BeverageSoda", "BeverageSoftDrink", "Beverage", "Food" } }
                elseif ft == "Base.WalkieTalkie2" then
                    return { primary = "ElectronicsRadio", category = "Electronics", expandedTags = { "ElectronicsRadio", "Electronics" } }
                elseif ft == "Base.Bag_DuffelBag" then
                    return { primary = "ContainerBagDuffel", category = "Container", expandedTags = { "ContainerBagDuffel", "Container" } }
                elseif ft == "Base.BookCarpentry1" then
                    return { primary = "SkillBook", category = "Literature", expandedTags = { "SkillBook", "Literature" } }
                elseif ft == "Base.CampingTentKit" then
                    return { primary = "BuildingSurvivalTent", category = "Building", expandedTags = { "BuildingSurvivalTent", "Building" } }
                end
                return nil
            end,
        }
        T.equal(WorldLoot.ClassifyItem({ fullType = "Base.VHS_Retail" }), "misc", "VHS Entertainment maps to misc via MarketSense")
        T.equal(WorldLoot.ClassifyItem({ fullType = "Base.Bullets9mmBox" }), "ammo", "AmmoBox maps to ammo (separated from Weapon)")
        T.equal(WorldLoot.ClassifyItem({ fullType = "Base.Pop" }), "water", "BeverageSoda maps to water (separated from Food)")
        T.equal(WorldLoot.ClassifyItem({ fullType = "Base.WalkieTalkie2" }), "electronics", "WalkieTalkie maps to electronics")
        T.equal(WorldLoot.ClassifyItem({ fullType = "Base.Bag_DuffelBag" }), "containers", "DuffelBag maps to containers")
        T.equal(WorldLoot.ClassifyItem({ fullType = "Base.BookCarpentry1" }), "literature", "SkillBook maps to literature")
        T.equal(WorldLoot.ClassifyItem({ fullType = "Base.CampingTentKit" }), "building", "TentKit maps to building")

        -- With ALL 13 MarketSense categories enabled, VHS tape matches policy
        local allPolicy = { enabled = true, categories = Cats.Defaults(true) }
        local okVhs, vhsCat = WorldLoot.MatchesPolicy({ fullType = "Base.VHS_Retail" }, allPolicy)
        T.equal(okVhs, true, "All-checked policy matches VHS Entertainment item via MarketSense")
        T.equal(vhsCat, "misc")

        -- ApplyNpcPolicyToAll copies one colonist's 'None' checklist to all specified colonists
        PNC.ScavengePolicy.SetNpcCategories("follower_roomy", Cats.Defaults(false))
        local okCopyAll = PNC.ScavengePolicy.ApplyNpcPolicyToAll("follower_roomy", { "follower_roomy", "follower_nearly_full" })
        T.equal(okCopyAll, true)
        local copiedSnap = PNC.ScavengePolicy.GetNpcSnapshot("follower_nearly_full")
        T.equal(Cats.HasAnyEnabled(copiedSnap.categories), false, "ApplyNpcPolicyToAll propagates None cleanly to squad")
        -- 23. Player-owned colonists default opportunistic scavenging to OFF while manual orders stay active
        local defaultColonist = {
            id = "colonist_default_off", alive = true, recruited = true,
            x = 500, y = 500, z = 0, runtime = {},
        }
        local defaultPol = WorldLoot.ResolvePolicy(defaultColonist, mockPlayer)
        T.equal(defaultPol.enabled, false, "player-owned colonist opportunistic scavenging defaults to OFF")
        T.equal(defaultPol.preferences.opportunisticScavenge, false, "default preference opportunisticScavenge is false")
        local orderPolOff = WorldLoot.ResolveEffectiveOrderPolicy(defaultColonist, mockPlayer, defaultPol)
        T.equal(orderPolOff.enabled, true, "explicit manual loot order stays enabled when opportunistic scavenge is OFF")

        -- Enabling opportunisticScavenge via ScavengeRuntime set_npc_preferences enables it & syncs record flag
        local origRegGet = PNC.Registry.Get
        PNC.Registry.Get = function(id)
            if id == "colonist_default_off" then return defaultColonist end
            return origRegGet(id)
        end
        local okPrefOn = Runtime.HandleRequest(mockPlayer, {
            action = "set_npc_preferences",
            npcId = "colonist_default_off",
            sourcePolicy = { containers = true, floorItems = true, corpses = true, allowStealing = false, opportunisticScavenge = true },
        })
        T.equal(okPrefOn, true, "set_npc_preferences enables opportunisticScavenge")
        T.equal(defaultColonist.opportunisticLootEnabled, true, "record opportunisticLootEnabled syncs to true")
        local enabledPol = WorldLoot.ResolvePolicy(defaultColonist, mockPlayer)
        T.equal(enabledPol.enabled, true, "ResolvePolicy becomes enabled once opportunisticScavenge is toggled ON")
        PNC.Registry.Get = origRegGet

        MarketSense = origMS
    end)

    T.test("psychopatz_inventory_fluid_roundtrip", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function javaList(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
            }
        end

        local fluids = {}
        local fluidByName = {}
        local function makeFluid(name)
            local fluid = {}
            function fluid:getFluidTypeString() return name end
            function fluid:getFluidType() return name end
            fluids[#fluids + 1] = fluid
            fluidByName[name] = fluid
            return fluid
        end

        makeFluid("Water")
        makeFluid("Coffee")

        Fluid = {
            getAllFluids = function() return javaList(fluids) end,
            Get = function(name)
                if type(name) == "table" then return name end
                return fluidByName[tostring(name)]
            end,
        }

        local function makeContainer(values, capacity, canEmpty, locked)
            local container = {
                values = {}, capacity = capacity or 1,
                canEmpty = canEmpty ~= false, locked = locked == true,
                rainCatcher = 0,
            }
            for name, amount in pairs(values or {}) do
                container.values[name] = amount
            end
            function container:getAmount()
                local total = 0
                for _, amount in pairs(self.values) do total = total + amount end
                return total
            end
            function container:getCapacity() return self.capacity end
            function container:setCapacity(value) self.capacity = value end
            function container:isInputLocked() return self.locked end
            function container:setInputLocked(value) self.locked = value end
            function container:canPlayerEmpty() return self.canEmpty end
            function container:setCanPlayerEmpty(value) self.canEmpty = value end
            function container:getRainCatcher() return self.rainCatcher end
            function container:setRainCatcher(value) self.rainCatcher = value end
            function container:getPrimaryFluid()
                local selected
                local selectedAmount = -1
                for name, amount in pairs(self.values) do
                    if amount > selectedAmount then
                        selected = fluidByName[name]
                        selectedAmount = amount
                    end
                end
                return selected
            end
            function container:getSpecificFluidAmount(fluid)
                return self.values[fluid:getFluidTypeString()] or 0
            end
            function container:Empty() self.values = {} end
            function container:addFluid(fluid, amount)
                local name = fluid:getFluidTypeString()
                local free = self.capacity - self:getAmount()
                self.values[name] = (self.values[name] or 0)
                    + math.max(0, math.min(amount, free))
            end
            function container:adjustAmount(value)
                local current = self:getAmount()
                if current <= 0 then return end
                local ratio = value / current
                for name, amount in pairs(self.values) do
                    self.values[name] = amount * ratio
                end
            end
            function container:removeFluid(amount)
                local current = self:getAmount()
                if current <= 0 then return end
                local ratio = math.max(0, (current - amount) / current)
                for name, value in pairs(self.values) do
                    self.values[name] = value * ratio
                end
            end
            return container
        end

        local function makeFluidItem(values, options)
            options = options or {}
            local item = {
                fullType = options.fullType or "Base.WaterBottle",
                condition = options.condition or 10,
                weight = options.weight or 1,
                container = makeContainer(values, options.capacity or 1,
                    options.canEmpty, options.locked),
                modData = {},
            }
            function item:getFullType() return self.fullType end
            function item:getCondition() return self.condition end
            function item:getConditionMax() return 10 end
            function item:setCondition(value) self.condition = value end
            function item:getActualWeight() return self.weight end
            function item:getWeight() return self.weight end
            function item:getFluidContainer() return self.container end
            function item:getModData() return self.modData end
            return item
        end

        local Inventory = require "PsychopatzCore/Inventory/PsychopatzInventory"
        local Portable = Inventory.PortableItemState
        local Types = Inventory.ItemTypeRegistry
        local C = require "PsychopatzCore/Inventory/PsychopatzInventoryConstants"
        local Tester = require "tools.test_kernel.lua.inventory_round_trip_tester"

        Types.load(nil)
        Types.scan({ "Base.WaterBottle" })

        local source = makeFluidItem({ Water = 0.6, Coffee = 0.4 }, {
            capacity = 2, canEmpty = false, locked = true,
        })
        source.container.rainCatcher = 0.25
        local record, reason = Inventory.encodeItem(source, 1)
        T.truthy(record, reason or "fluid record missing")
        T.equal(record[C.CODEC_ID], C.CODEC_FLUID, "fluid codec selected")
        T.truthy(C.FLAG_FLUID and record[C.FLAGS] % (C.FLAG_FLUID * 2)
            >= C.FLAG_FLUID, "fluid flag selected")
        T.equal(#record[C.STATE][#record[C.STATE]].fluids, 2,
            "mixture components captured")
        T.equal(record[C.STATE][#record[C.STATE]].fluidCanPlayerEmpty, false,
            "sealed state captured")

        local decoded
        decoded, reason = Inventory.decodeItem(record, function()
            return makeFluidItem(nil, { capacity = 1 })
        end)
        T.truthy(decoded, reason or "fluid record failed to decode")
        local decodedContainer = decoded:getFluidContainer()
        T.near(decodedContainer:getAmount(), 1, 0.0001, "fluid total restored")
        T.near(decodedContainer:getSpecificFluidAmount(fluidByName.Water), 0.6,
            0.0001, "water component restored")
        T.near(decodedContainer:getSpecificFluidAmount(fluidByName.Coffee), 0.4,
            0.0001, "coffee component restored")
        T.equal(decodedContainer.capacity, 2, "fluid capacity restored")
        T.equal(decodedContainer.canEmpty, false, "sealed state restored")
        T.equal(decodedContainer.locked, true, "input lock restored")
        T.near(decodedContainer.rainCatcher, 0.25, 0.0001,
            "rain catcher state restored")

        local sparseTarget = makeFluidItem({ Water = 1 }, { capacity = 1 })
        local applied, applyReason = Portable.ApplyFluid(
            sparseTarget, { fluidAmount = 0.5 }
        )
        T.equal(applied, true, applyReason or "sparse fluid delta failed")
        T.near(sparseTarget:getFluidContainer():getAmount(), 0.5, 0.0001,
            "amount-only fluid delta restored against native default")
        T.near(sparseTarget:getFluidContainer():getSpecificFluidAmount(
            fluidByName.Water), 0.5, 0.0001,
            "amount-only fluid delta preserved native mixture type")

        local emptyTarget = makeFluidItem({ Water = 1 }, { capacity = 1 })
        applied, applyReason = Portable.ApplyFluid(emptyTarget, { fluidAmount = 0 })
        T.equal(applied, true, applyReason or "empty fluid delta failed")
        T.near(emptyTarget:getFluidContainer():getAmount(), 0, 0.0001,
            "explicit empty fluid delta did not clear native default")

        local Transfer = T.load("PsychopatzCore", "server",
            "PsychopatzCore/Inventory/PsychopatzItemTransfer.lua")
        local transferState = Transfer.CaptureState(source)
        local transferred = makeFluidItem(nil, { capacity = 1 })
        Transfer.ApplyState(transferred, transferState)
        T.near(transferred:getFluidContainer():getAmount(), 1, 0.0001,
            "item transfer restored fluid amount")
        T.equal(transferred:getFluidContainer().canEmpty, false,
            "item transfer restored sealed state")
        T.equal(#transferState.fluids, 2, "item transfer captured mixture")

        local roundTripped, checks = Tester.test(source, function()
            return makeFluidItem(nil, { capacity = 1 })
        end)
        T.truthy(roundTripped, checks and "fluid record changed during round trip")

        local food = {
            fullType = "Base.FractionalApple", isFood = true,
            hungChange = -0.15, thirstChange = -0.1, age = 2,
        }
        function food:getFullType() return self.fullType end
        function food:getCondition() return 10 end
        function food:getConditionMax() return 10 end
        function food:getActualWeight() return 0.2 end
        function food:getWeight() return 0.2 end
        function food:getAge() return self.age end
        function food:setAge(value) self.age = value end
        function food:isCooked() return false end
        function food:setCooked(value) self.cooked = value end
        function food:isBurnt() return false end
        function food:setBurnt(value) self.burnt = value end
        function food:isFrozen() return false end
        function food:setFrozen(value) self.frozen = value end
        function food:getHungChange() return self.hungChange end
        function food:setHungChange(value) self.hungChange = value end
        function food:getThirstChange() return self.thirstChange end
        function food:setThirstChange(value) self.thirstChange = value end
        function food:getModData() return {} end

        local foodRoundTrip = Tester.test(food, function()
            local copy = {
                fullType = "Base.FractionalApple", isFood = true,
                hungChange = 0, thirstChange = 0, age = 0,
            }
            function copy:getFullType() return self.fullType end
            function copy:getCondition() return 10 end
            function copy:getConditionMax() return 10 end
            function copy:getActualWeight() return 0.2 end
            function copy:getWeight() return 0.2 end
            function copy:getAge() return self.age end
            function copy:setAge(value) self.age = value end
            function copy:isCooked() return self.cooked == true end
            function copy:setCooked(value) self.cooked = value end
            function copy:isBurnt() return self.burnt == true end
            function copy:setBurnt(value) self.burnt = value end
            function copy:isFrozen() return self.frozen == true end
            function copy:setFrozen(value) self.frozen = value end
            function copy:getHungChange() return self.hungChange end
            function copy:setHungChange(value) self.hungChange = value end
            function copy:getThirstChange() return self.thirstChange end
            function copy:setThirstChange(value) self.thirstChange = value end
            function copy:getModData() return {} end
            return copy
        end)
        T.truthy(foodRoundTrip, "mutable food state did not round trip")
    end)
end)

return T.finish("inventory_equipment.inventory_equipment_bravo")
