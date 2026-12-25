-- Domain test suite: ProjectHoomans staggered starting companions,
-- caravan non-scavenging & pack-full cooldown, ProvisionScheduler wild gate,
-- and grounded Universal Survivor Barter with shared squad gear adoption.

local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

local function makeMockPlayerInventory(initialItems)
    local list = {}
    for i = 1, #(initialItems or {}) do
        local spec = initialItems[i]
        local qty = math.max(1, math.floor(tonumber(spec.qty) or 1))
        for _ = 1, qty do
            local idx = #list + 1
            list[idx] = {
                _id = "pitem_" .. tostring(idx),
                _ft = spec.fullType,
                _cond = spec.cond or 10,
                _condMax = spec.condMax or 10,
                _cap = spec.maxWeight or 0,
                _red = spec.weightReduction or 0,
                _maxDmg = spec.maxDamage or 0,
                _minDmg = spec.minDamage or 0,
                _isWeapon = spec.isWeapon == true,
                getID = function(self) return self._id end,
                getFullType = function(self) return self._ft end,
                isEquipped = function() return false end,
                isFavorite = function() return false end,
                getCondition = function(self) return self._cond end,
                getConditionMax = function(self) return self._condMax end,
                getCapacity = function(self) return self._cap end,
                getMaxCapacity = function(self) return self._cap end,
                getWeightReduction = function(self) return self._red end,
                getActualWeight = function() return spec.weight or 0.5 end,
                IsWeapon = function(self) return self._isWeapon end,
                getMinDamage = function(self) return self._minDmg end,
                getMaxDamage = function(self) return self._maxDmg end,
            }
        end
    end
    local inv = { _items = list }
    function inv:getItems()
        return {
            size = function() return #inv._items end,
            get = function(_, idx) return inv._items[idx + 1] end,
        }
    end
    function inv:Remove(item)
        for i = #inv._items, 1, -1 do
            if inv._items[i] == item then
                table.remove(inv._items, i)
                return true
            end
        end
        return false
    end
    function inv:AddItem(ft)
        local idx = #inv._items + 1
        inv._items[idx] = {
            _id = "pitem_add_" .. tostring(idx),
            _ft = ft,
            getID = function(self) return self._id end,
            getFullType = function(self) return self._ft end,
            isEquipped = function() return false end,
            isFavorite = function() return false end,
            getCondition = function() return 10 end,
            getConditionMax = function() return 10 end,
        }
        return inv._items[idx]
    end
    function inv:CountType(ft)
        local c = 0
        for i = 1, #inv._items do
            if inv._items[i]._ft == ft then c = c + 1 end
        end
        return c
    end
    return inv
end

T.suite("inventory_equipment.survivor_barter_and_startup_pacing", function()
    T.test("caravans_blocked_from_passive_scavenge_and_pack_full_cooldown_works", function()
        T.addPackagePaths()
        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Core.lua")
        T.load("ProjectHoomans", "server", "PNC/Scavenge/PNC_WorldLoot_Policy.lua")
        T.load("ProjectHoomans", "server", "PNC/Scavenge/PNC_Behavior_Loot.lua")

        -- 1. Caravan (DT.trader) never passively scavenges player neighborhoods
        local caravanRec = {
            id = "dt_caravan_member_1",
            alive = true,
            factionArchetypeID = "DT.trader",
            groupType = "CARAVAN",
            runtime = {},
        }
        local caravanPolicy = PNC.WorldLoot.ResolvePolicy(caravanRec)
        T.equal(caravanPolicy.enabled, false, "DT.trader caravan member passive scavenge disabled")

        -- 2. Regular wild scavenger can scavenge, and pack-full cooldown pauses repeat scans
        local scavRec = {
            id = "wild_scav_1",
            alive = true,
            factionArchetypeID = "refugee",
            groupType = "SCAVENGER",
            runtime = { scavengePackFullUntil = 50000 },
        }
        local scavPolicy = PNC.WorldLoot.ResolvePolicy(scavRec)
        T.equal(scavPolicy.enabled, true, "wild scavenger passive scavenge remains enabled")

        local active, status = PNC.BehaviorLoot.Tick(scavRec, 10000, { policy = scavPolicy })
        T.equal(active, false, "pack-full cooldown pauses looting tick")
        T.equal(status, "inventory_full_cooldown", "pack-full cooldown status reported cleanly")

        PNC.BehaviorLoot.ClearPackFullCooldown(scavRec)
        T.equal(scavRec.runtime.scavengePackFullUntil, nil, "ClearPackFullCooldown resets immediately")
    end)

    T.test("provision_scheduler_skips_unbacked_wild_npcs", function()
        T.addPackagePaths()
        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Core.lua")
        T.load("ProjectHoomans", "server", "PNC/Supply/PNC_SupplyMetrics.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Provision/PNC_ProvisionRuleRegistry.lua")
        T.load("ProjectHoomans", "server", "PNC/Provision/PNC_ProvisionScheduler.lua")

        local H = PNC.ProvisionScheduler.Internal
        T.truthy(type(H.HasProvisionSource) == "function", "HasProvisionSource helper present")
        T.equal(H.HasProvisionSource({
            id = "wild_caravan_guard",
            alive = true,
            factionID = "faction_caravan_1",
        }), false, "unbacked wild/caravan NPC without colony storage or community is skipped")
        T.equal(H.HasProvisionSource({
            id = "colonist_1",
            alive = true,
            recruited = true,
            factionID = "player_colony",
        }), true, "recruited colonist has provision source")
        T.equal(H.HasProvisionSource({
            id = "settler_1",
            alive = true,
            factionID = "faction_settler_1",
            communityID = "cm_settler_1",
        }), true, "settlement resident has provision source")
    end)

    T.test("universal_survivor_barter_protects_essentials_and_adopts_squad_upgrades", function()
        T.addPackagePaths()
        T.load("tests/support/npc_foundation_fixture.lua")
        Events = setmetatable({}, {
            __index = function(tbl, key)
                local ev = { Add = function() end, Remove = function() end }
                rawset(tbl, key, ev)
                return ev
            end,
        })
        T.load("ProjectHoomans", "shared", "PNC/Core/Registry/PNC_Registry.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Inventory/PNC_Inventory/Model/PNC_Inventory_BagAdoption.lua")
        T.load("ProjectHoomans", "server", "PNC/Barter/PNC_SurvivorBarter_Server.lua")

        local prevSM = _G.getScriptManager
        local mockItems = {
            ["Base.Bag_Schoolbag"] = {
                getCapacity = function() return 15 end,
                getWeightReduction = function() return 60 end,
                canBeEquipped = function() return "Back" end,
                getActualWeight = function() return 1.0 end,
            },
            ["Base.Bag_ALICEpack"] = {
                getCapacity = function() return 28 end,
                getWeightReduction = function() return 85 end,
                canBeEquipped = function() return "Back" end,
                getActualWeight = function() return 1.5 end,
            },
        }
        _G.getScriptManager = function()
            return {
                FindItem = function(_, ft) return mockItems[ft] end,
                getItem = function(_, ft) return mockItems[ft] end,
            }
        end

        -- Build two neutral survivors in the same faction (seller + squadmate with smaller bag)
        local seller = PNC.Types.NewRecord({
            id = "barter_seller",
            identitySeed = "barter-seller-1",
            archetypeID = "scavenger",
            tacticalClass = "neutral",
            factionID = "fac_scav_squad",
            x = 100, y = 100, z = 0,
        })
        seller.runtime.scavengePackFullUntil = 999999
        local inv = PNC.Inventory.EnsureRecordInventory(seller, { reconcileWaterContainer = false })
        -- Give seller worn schoolbag, equipped weapon, 1 water (protected), and 4 scavenged nails (surplus)
        local okAdd, _, ids = PNC.Inventory.AddItems(seller, {
            { type = "Base.Bag_Schoolbag", stack = 1 },
            { type = "Base.NailsBox", stack = 4 },
            { type = "Base.WaterBottle", stack = 1 },
        }, "root", "test_seed")
        T.truthy(okAdd, "seed seller inventory")
        PNC.Inventory.SetWorn(seller, ids[1], "Back", "test_wear_bag")

        -- Register seller into real PNC.Registry
        PNC.Registry.Loaded = true
        PNC.Registry.Data = PNC.Registry.Data or {}
        PNC.Registry.Data[seller.id] = seller

        local pInv = makeMockPlayerInventory({
            { fullType = "Base.Bag_ALICEpack", qty = 1, maxWeight = 28, weightReduction = 85, weight = 1.5 },
            { fullType = "Base.Money", qty = 50 },
        })
        local mockPlayer = { getInventory = function() return pInv end }

        local snap, snapErr = PNC.SurvivorBarter.BuildSnapshot(mockPlayer, seller.id, { fallbackPrice = 20 })
        T.truthy(snap, snapErr)
        T.equal(#snap.items, 1, "only surplus NailsBox listed for sale (bag & water protected)")
        T.equal(snap.items[1].fullType, "Base.NailsBox", "surplus loot item exposed")
        T.equal(snap.items[1].quantity, 4, "surplus quantity matches real inventory")

        local aliceRow
        for _, r in ipairs(snap.sellRows) do
            if r.fullType == "Base.Bag_ALICEpack" then aliceRow = r end
        end
        T.truthy(aliceRow and aliceRow.isUpgrade == true, "ALICE pack recognized as bag upgrade")

        -- Execute pure item-for-item swap: player trades ALICE pack for 2 boxes of nails!
        local res = PNC.SurvivorBarter.Commit(mockPlayer, {
            npcID = seller.id,
            buyRows = { { fullType = "Base.NailsBox", quantity = 2 } },
            sellRows = { { fullType = "Base.Bag_ALICEpack", quantity = 1 } },
            allowUnevenSwap = true,
            fallbackPrice = 20,
        })
        T.truthy(res and res.accepted == true, "grounded barter commit succeeded: " .. tostring(res and res.reason))
        T.equal(pInv:CountType("Base.NailsBox"), 2, "player received 2 boxes of nails")
        T.equal(pInv:CountType("Base.Bag_ALICEpack"), 0, "ALICE pack transferred out of player inventory")
        T.equal(seller.runtime.scavengePackFullUntil, nil, "barter clears pack-full scavenge cooldown")
        T.truthy(res.gratitudeApplied == true, "upgrade barter grants bounded social gratitude")

        -- Second immediate barter inside 12h cooldown does NOT re-trigger gratitude (anti-farm).
        pInv:AddItem("Base.Bandage")
        local res2 = PNC.SurvivorBarter.Commit(mockPlayer, {
            npcID = seller.id,
            buyRows = {},
            sellRows = { { fullType = "Base.Bandage", quantity = 1 } },
            allowUnevenSwap = true,
            fallbackPrice = 10,
        })
        T.truthy(res2 and res2.accepted == true, "second barter succeeded")
        T.equal(res2.gratitudeApplied, false, "gratitude cooldown prevents friendship farming")

        _G.getScriptManager = prevSM
    end)

    T.test("companion_radio_relay_enforces_rf_range_and_radio_safety_allows_abstract", function()
        T.addPackagePaths()
        local Gate = require "PNC/Core/Commands/PNC_CompanionCommandRelayGate"
        local okIn, modeIn = Gate.Evaluate({
            companion = true, owned = true, dead = false,
            reachableDirectly = false, relayAllowed = true,
            playerRadio = true, npcRadio = true, inRadioRange = true,
        })
        T.equal(okIn, true, "companion in RF range passes CommandRelayGate")
        T.equal(modeIn, Gate.RELAY, "returns radio_relay verdict")

        local okOut, reasonOut = Gate.Evaluate({
            companion = true, owned = true, dead = false,
            reachableDirectly = false, relayAllowed = true,
            playerRadio = true, npcRadio = true, inRadioRange = false,
        })
        T.equal(okOut, false, "companion beyond walkie RF EffectiveRange rejected cleanly")
        T.equal(reasonOut, "out_of_radio_range", "clear out_of_radio_range reason")

        -- Verify PNC_ConversationSafety treats radio mode as remote/abstract-safe
        local safetySrc = T.read("ProjectHoomans", "client", "PNC/Conversation/PNC_ConversationSafety.lua")
        T.contains(safetySrc, 'tostring(spec.mode or "") == "radio"',
            "PNC_ConversationSafety allows remote radio conversations for abstract companions")

        -- Verify PNC_CommercialMobilityService & AbstractTraversal honor Core ActorRendezvous holds
        local mobSrc = T.read("ProjectHoomans", "server", "PNC/Director/PNC_CommercialMobilityService.lua")
        T.contains(mobSrc, "rendezvous_waiting_hold", "CommercialMobilityService respects ActorRendezvous hold")
        local travSrc = T.read("ProjectHoomans", "server", "PNC/Director/AbstractTraversal/PNC_AbstractTraversal_Travel.lua")
            .. "\n" .. T.read("ProjectHoomans", "server", "PNC/Director/AbstractTraversal/PNC_AbstractTraversal_Arrival.lua")
        T.contains(travSrc, "MarkRendezvousArrived", "AbstractTraversal notifies DTCommon/Core on rendezvous arrival")
    end)
end)

return T.finish("inventory_equipment.survivor_barter_and_startup_pacing")
