-- Smoke test for Phase 1 (mobile-only 14d/7d starvation + settlement provision backing)
-- and Phase 2 (actor-agnostic opportunistic WorldLoot with safe-zone bounds, looter theft
-- override, physical removal into unified PNC.Inventory, consumption, and capacity checks).

local T = require "tests/support/test"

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

-- 9. Safe-zone theft witness alert, pickup cue, ConvoDSL reload & ActorReference pronouns
local ConvoDSL = require "PNC/ConvoEngine/ConvoDSL/ConvoDSL"
local Catalog = require "PNC/ConvoEngine/Dialogue/ResponseCatalog"
local diag = ConvoDSL.Reload("EN")
T.equal(#(diag.errors or {}), 0,
    "EN ConvoBlocks including world_loot.convo must load with zero errors: " .. table.concat(diag.errors or {}, "; "))
local lootPool = Catalog.Get("semantic.social.world_loot")
T.truthy(lootPool and type(lootPool.variants) == "table" and #lootPool.variants >= 16,
    "semantic.social.world_loot pool must contain pickup, pack_full, sustenance, and theft lines")

local theftEvents = {}
local perfCues = {}
local emittedDialogueBeats = {}
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Events = {
    emit = function(ev, p) theftEvents[#theftEvents + 1] = { event = ev, payload = p } end,
}
PNC.Semantics = {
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
T.load(T.path("ProjectHoomans", "shared", "PNC/Semantics/PNC_ActorReference.lua"))
T.load(T.path("ProjectHoomans", "server", "PNC/Semantics/Beats/PNC_SemanticBeats_WorldLoot.lua"))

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
T.equal(theftTokens["addressee.name"], "thief", "unknown looter does not bleed proper name")
T.equal(theftTokens["thief.subj"], "she", "ActorReference resolves female subject pronoun")
T.equal(theftTokens["thief.obj"], "her", "ActorReference resolves female object pronoun")
T.equal(theftTokens["thief.poss"], "her", "ActorReference resolves female possessive pronoun")
T.equal(theftTokens["slot.item"], "water bottle full", "item name is humanized for dialogue")

-- 10. MarketSense-aware "just found" variants (treat, high-value jackpot, quality, container source)
local Beats = PNC.Semantics.DialogueBeats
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
T.equal(emittedDialogueBeats[delBefore + 1].payload.tokens["delegate.name"], "Armand")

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

T.finish("pnc_world_loot_and_survival_smoke")
