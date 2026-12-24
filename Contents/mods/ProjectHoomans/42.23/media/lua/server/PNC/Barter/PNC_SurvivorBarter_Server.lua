-- Grounded, server-authoritative Universal Survivor Barter for ProjectHoomans.
--
-- Reuses PsychopatzCore.Actors.BarterEval + real PNC.Inventory + MarketSense
-- (zero fake virtual inventories, zero split systems):
--   * Projects ONLY tradable surplus (essentials protected: worn gear, weapons,
--     matching ammo, radio, minimum bandages/water/food floor).
--   * Evaluates player offers dynamically against live needs, weather protection,
--     and bag/weapon/armor upgrades (enforcing 0.92x no-arbitrage ceiling).
--   * Supports pure item-for-item swaps + modest pocket cash ($0-$80).
--   * On commit, moves real items directly into PNC.Inventory, triggers shared
--     squad/individual ReconcileSquadLoadout so bags/weapons/armor are visibly
--     equipped immediately, clears pack-full cooldown, and grants bounded
--     PsychopatzSocial gratitude (12-hour per-actor cooldown).
-- Kahlua2-safe Lua 5.1 (zero bare table.sort).

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

PNC = PNC or {}
PNC.SurvivorBarter = PNC.SurvivorBarter or {}

local Barter = PNC.SurvivorBarter
local BarterEval = require "PsychopatzCore/Actors/PsychopatzBarterEval"
local WeatherDressing = require "PsychopatzCore/Actors/PsychopatzWeatherDressing"
local CoreInventory = require "PsychopatzCore/Inventory/PsychopatzInventory"
local PCUtil = require "PsychopatzCore/Collections/PC_Util"

Barter.CMD_REQUEST = "SurvivorBarterRequest"
Barter.CMD_COMMIT = "SurvivorBarterCommit"
Barter.CMD_SNAPSHOT = "SurvivorBarterSnapshot"
Barter.CMD_RESULT = "SurvivorBarterResult"
Barter.GRATITUDE_COOLDOWN_HOURS = 12
Barter.MAX_RANGE_TILES = 10

local function sortRowByName(a, b)
    local na = tostring(a.displayName or a.fullType or "")
    local nb = tostring(b.displayName or b.fullType or "")
    if na ~= nb then return na < nb end
    return tostring(a.fullType or "") < tostring(b.fullType or "")
end

local function worldAgeHours()
    local sig = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    if sig and type(sig.GetWorldAgeHours) == "function" then
        return tonumber(sig.GetWorldAgeHours()) or 0
    end
    local gt = type(getGameTime) == "function" and getGameTime() or nil
    if gt and type(gt.getWorldAgeHours) == "function" then
        return tonumber(gt:getWorldAgeHours()) or 0
    end
    return 0
end

local function safeNum(val, fallback)
    local n = tonumber(val)
    if n == nil or n ~= n or n == math.huge or n == -math.huge then
        return fallback or 0
    end
    return n
end

local function isHostileOrIneligible(record)
    if type(record) ~= "table" or record.alive == false then
        return true, "npc_unavailable"
    end
    local tc = string.lower(tostring(record.tacticalClass or ""))
    if tc == "hostile" or tc == "raider" then
        return true, "npc_hostile"
    end
    local rt = type(record.runtime) == "table" and record.runtime or nil
    if rt and (rt.inCombat == true or rt.target ~= nil or rt.incapacitated == true) then
        return true, "npc_busy_combat"
    end
    return false, nil
end

local function primaryAmmoFor(record, inv)
    local priID = inv and inv.equipped and inv.equipped.primary or nil
    local priItem = priID and inv.items and inv.items[priID] or nil
    if not priItem or not priItem.type then return nil end
    local sm = type(getScriptManager) == "function" and getScriptManager() or nil
    local si = sm and ((type(sm.FindItem) == "function" and sm:FindItem(priItem.type))
        or (type(sm.getItem) == "function" and sm:getItem(priItem.type))) or nil
    if si and type(si.getAmmoType) == "function" then
        local ok, ammo = pcall(si.getAmmoType, si)
        if ok and ammo and tostring(ammo) ~= "" then
            local s = tostring(ammo)
            if not string.find(s, ".", 1, true) then s = "Base." .. s end
            return s
        end
    end
    return nil
end

local function buildActorEvalState(record, inv)
    local worn = type(record.equipment) == "table" and record.equipment.worn or {}
    local prot = WeatherDressing.ComputeProtection(worn, record.runtime and record.runtime.weatherOverlay)
    local bagScore, armorScore, weaponScore = 0, 0, 0
    local bandageCount, foodCount, waterCount = 0, 0, 0
    for _, item in pairs(inv and inv.items or {}) do
        if type(item) == "table" then
            local ft = string.lower(tostring(item.type or ""))
            local qty = math.max(1, math.floor(safeNum(item.stack, 1)))
            if string.find(ft, "bandage", 1, true) or string.find(ft, "rippedsheets", 1, true) then
                bandageCount = bandageCount + qty
            elseif string.find(ft, "water", 1, true) then
                waterCount = waterCount + qty
            elseif string.find(ft, "tinned", 1, true) or string.find(ft, "canned", 1, true)
                or string.find(ft, "crisps", 1, true) or string.find(ft, "beans", 1, true)
            then
                foodCount = foodCount + qty
            end
        end
    end
    for _, wornID in pairs(inv and inv.worn or {}) do
        local it = inv.items[wornID]
        if type(it) == "table" then
            if it.bagContainer ~= nil then
                bagScore = math.max(bagScore, BarterEval.ScoreBag(it.type, it))
            else
                armorScore = math.max(armorScore, BarterEval.ScoreArmor(it.type, it))
            end
        end
    end
    local priID = inv and inv.equipped and inv.equipped.primary or nil
    local priItem = priID and inv.items[priID] or nil
    if priItem then
        weaponScore = BarterEval.ScoreWeapon(priItem.type, priItem, 0)
    end
    local usedWeight = safeNum(inv and inv.cachedWeight, 0)
    local maxWeight = safeNum(inv and inv.maxWeight, 22)
    local health = type(record.health) == "table" and record.health or {}
    local needs = type(record.needs) == "table" and record.needs or {}
    return {
        currentBagScore = bagScore,
        currentArmorScore = armorScore,
        currentWeaponScore = weaponScore,
        primaryAmmoType = primaryAmmoFor(record, inv),
        freeCarryWeight = math.max(0, maxWeight - usedWeight),
        weatherBand = WeatherDressing.GetBand(),
        clothingInsulation = prot.insulation,
        clothingWaterRes = prot.waterRes,
        needs = {
            bleeding = health.bleeding == true,
            wounded = (tonumber(health.current) or 100) < 75,
            hunger = safeNum(needs.hunger, 0),
            thirst = safeNum(needs.thirst, 0),
            bandageCount = bandageCount,
            foodCount = foodCount,
            waterCount = waterCount,
        },
        relationshipModifier = 0,
    }
end

local function ensurePocketCash(record)
    record.runtime = type(record.runtime) == "table" and record.runtime or {}
    if record.runtime.barterPocketCash == nil then
        local role = record.role or (record.affiliation and record.affiliation.role) or "civilian"
        record.runtime.barterPocketCash = BarterEval.DerivePocketCash(
            record.identitySeed or record.id, role, worldAgeHours()
        )
    end
    return math.max(0, math.floor(safeNum(record.runtime.barterPocketCash, 0)))
end

local function squadMembersFor(record)
    local members = { record }
    local seen = { [tostring(record.id)] = true }
    local fID = record.factionID or (record.affiliation and record.affiliation.factionID) or nil
    if fID and PNC.Factions and type(PNC.Factions.GetMembers) == "function"
        and PNC.Registry and type(PNC.Registry.Get) == "function"
    then
        local rx, ry = safeNum(record.x, 0), safeNum(record.y, 0)
        for _, m in ipairs(PNC.Factions.GetMembers(fID) or {}) do
            local mid = tostring(m and (m.npcID or m.id) or "")
            if mid ~= "" and not seen[mid] then
                local rec = PNC.Registry.Get(mid)
                if rec and rec.alive ~= false then
                    local dx = safeNum(rec.x, rx) - rx
                    local dy = safeNum(rec.y, ry) - ry
                    if (dx * dx + dy * dy) <= (24 * 24) then
                        seen[mid] = true
                        members[#members + 1] = rec
                    end
                end
            end
        end
    end
    return members
end

function Barter.BuildSnapshot(player, npcID, options)
    options = type(options) == "table" and options or {}
    local record = type(npcID) == "table" and npcID
        or (PNC.Registry and type(PNC.Registry.Get) == "function" and PNC.Registry.Get(tostring(npcID or "")))
        or nil
    local blocked, blockReason = isHostileOrIneligible(record)
    if blocked then return nil, blockReason end

    local inv = PNC.Inventory and type(PNC.Inventory.EnsureRecordInventory) == "function"
        and PNC.Inventory.EnsureRecordInventory(record, { reconcileWaterContainer = false })
        or record.inventory
    if type(inv) ~= "table" then return nil, "npc_inventory_unavailable" end

    local actorState = buildActorEvalState(record, inv)
    local surplus = BarterEval.PartitionSurplus(inv.items or {}, {
        primaryAmmoType = actorState.primaryAmmoType,
    })

    local stockItems = {}
    local byType = {}
    for i = 1, #surplus do
        local s = surplus[i]
        local intrinsic = BarterEval.ResolveIntrinsicPrice(s.fullType, s.item, options.fallbackPrice or 12)
        if intrinsic >= 1 then
            local unitBuy = math.max(1, math.floor(intrinsic * BarterEval.DEFAULT_BASE_MARGIN_BUY + 0.5))
            local bucket = byType[s.fullType]
            if not bucket then
                bucket = {
                    fullType = s.fullType,
                    displayName = s.fullType,
                    quantity = 0,
                    unitPrice = unitBuy,
                    sellPrice = math.max(1, math.floor(unitBuy * 0.50)),
                    itemIDs = {},
                }
                byType[s.fullType] = bucket
                stockItems[#stockItems + 1] = bucket
            end
            bucket.quantity = bucket.quantity + s.quantity
            bucket.itemIDs[#bucket.itemIDs + 1] = s.itemId
        end
    end
    PCUtil.sort(stockItems, sortRowByName)

    -- Evaluate player's physical inventory items against the NPC's live state.
    local sellRows = {}
    local pInv = player and type(player.getInventory) == "function" and player:getInventory() or nil
    if pInv and type(pInv.getItems) == "function" then
        local rawItems = pInv:getItems()
        local count = rawItems and type(rawItems.size) == "function" and rawItems:size() or 0
        local grouped = {}
        for idx = 0, count - 1 do
            local pItem = rawItems:get(idx)
            if pItem and type(pItem.getFullType) == "function" then
                local ft = tostring(pItem:getFullType() or "")
                local equipped = (type(pItem.isEquipped) == "function" and pItem:isEquipped() == true)
                local fav = (type(pItem.isFavorite) == "function" and pItem:isFavorite() == true)
                if ft ~= "" and not equipped and not fav and ft ~= "Base.Money" and ft ~= "Base.MoneyBundle" then
                    local eval = BarterEval.EvaluateSurvivorOffer(actorState, ft, pItem, {
                        fallbackPrice = options.fallbackPrice or 12,
                    })
                    local g = grouped[ft]
                    if not g then
                        g = {
                            fullType = ft,
                            quantity = 0,
                            unitPrice = eval.unitPrice or 0,
                            refused = eval.refused == true,
                            refusedReason = eval.refusedReason,
                            priceTagText = eval.priceTagText,
                            priceTooltip = eval.priceTooltip,
                            isUpgrade = eval.isUpgrade == true,
                            isUrgentNeed = eval.isUrgentNeed == true,
                            itemIDs = {},
                        }
                        grouped[ft] = g
                        sellRows[#sellRows + 1] = g
                    end
                    g.quantity = g.quantity + 1
                    if type(pItem.getID) == "function" then
                        g.itemIDs[#g.itemIDs + 1] = tostring(pItem:getID())
                    end
                end
            end
        end
        PCUtil.sort(sellRows, sortRowByName)
    end

    local pocketCash = ensurePocketCash(record)
    local displayName = (type(record.identity) == "table" and record.identity.displayName)
        or record.displayName or record.name or "Survivor"
    return {
        mode = "survivor_barter",
        npcID = tostring(record.id),
        traderID = "barter:" .. tostring(record.id),
        displayName = tostring(displayName),
        stockLabel = "Spare Gear & Loot",
        budget = pocketCash,
        stockVersion = math.max(1, math.floor(safeNum(inv.revision, 1))),
        usedWeight = safeNum(inv.cachedWeight, 0),
        maxWeight = safeNum(inv.maxWeight, 22),
        items = stockItems,
        sellRows = sellRows,
        allowItemForItemBarter = true,
    }
end

local function findPlayerItemByType(pInv, fullType)
    if not pInv or type(pInv.getItems) ~= "function" then return nil end
    local items = pInv:getItems()
    local n = items and type(items.size) == "function" and items:size() or 0
    for i = 0, n - 1 do
        local it = items:get(i)
        if it and type(it.getFullType) == "function"
            and tostring(it:getFullType()) == tostring(fullType)
            and not (type(it.isEquipped) == "function" and it:isEquipped() == true)
            and not (type(it.isFavorite) == "function" and it:isFavorite() == true)
        then
            return it
        end
    end
    return nil
end

local function playerCashCount(pInv)
    if not pInv or type(pInv.getItems) ~= "function" then return 0 end
    local items = pInv:getItems()
    local n = items and type(items.size) == "function" and items:size() or 0
    local total = 0
    for i = 0, n - 1 do
        local it = items:get(i)
        local ft = it and type(it.getFullType) == "function" and tostring(it:getFullType()) or ""
        if ft == "Base.Money" then total = total + 1
        elseif ft == "Base.MoneyBundle" then total = total + 100 end
    end
    return total
end

local function adjustPlayerCash(pInv, delta)
    if not pInv or delta == 0 then return true end
    if delta > 0 then
        if type(pInv.AddItems) == "function" then
            pInv:AddItems("Base.Money", delta)
            return true
        elseif type(pInv.AddItem) == "function" then
            for _ = 1, delta do pInv:AddItem("Base.Money") end
            return true
        end
        return false
    end
    local toRemove = math.abs(delta)
    if playerCashCount(pInv) < toRemove then return false end
    local items = pInv:getItems()
    local removed = 0
    for i = (items:size() - 1), 0, -1 do
        if removed >= toRemove then break end
        local it = items:get(i)
        local ft = it and type(it.getFullType) == "function" and tostring(it:getFullType()) or ""
        if ft == "Base.Money" then
            pInv:Remove(it)
            removed = removed + 1
        end
    end
    return removed >= toRemove
end

-- Server-authoritative commit: executes pure item-for-item swaps + pocket cash
-- directly against the NPC's real PNC.Inventory and immediately adopts upgrades
-- across the NPC's squad!
function Barter.Commit(player, request)
    request = type(request) == "table" and request or {}
    local npcID = tostring(request.npcID or "")
    if npcID == "" then return { accepted = false, reason = "npc_required" } end
    local record = PNC.Registry and type(PNC.Registry.Get) == "function" and PNC.Registry.Get(npcID) or nil
    local blocked, blockReason = isHostileOrIneligible(record)
    if blocked then return { accepted = false, reason = blockReason } end

    local pInv = player and type(player.getInventory) == "function" and player:getInventory() or nil
    if not pInv then return { accepted = false, reason = "player_inventory_unavailable" } end

    local inv = PNC.Inventory and PNC.Inventory.EnsureRecordInventory(record, { reconcileWaterContainer = false })
    if not inv then return { accepted = false, reason = "npc_inventory_unavailable" } end

    local buyRows = type(request.buyRows) == "table" and request.buyRows or {}
    local sellRows = type(request.sellRows) == "table" and request.sellRows or {}
    if #buyRows == 0 and #sellRows == 0 then
        return { accepted = false, reason = "empty_barter" }
    end

    local actorState = buildActorEvalState(record, inv)
    local surplus = BarterEval.PartitionSurplus(inv.items or {}, {
        primaryAmmoType = actorState.primaryAmmoType,
    })
    local surplusByType = {}
    for i = 1, #surplus do
        local s = surplus[i]
        surplusByType[s.fullType] = surplusByType[s.fullType] or {}
        surplusByType[s.fullType][#surplusByType[s.fullType] + 1] = s
    end

    -- 1. Validate buy rows (from NPC surplus -> player)
    local buyPlan = {}
    local buyTotal = 0
    for i = 1, #buyRows do
        local row = buyRows[i]
        local ft = tostring(row.fullType or "")
        local qty = math.max(0, math.floor(safeNum(row.quantity, 0)))
        if ft == "" or qty <= 0 then
            return { accepted = false, reason = "invalid_buy_row" }
        end
        local avail = surplusByType[ft] or {}
        local totalAvail = 0
        for j = 1, #avail do totalAvail = totalAvail + avail[j].quantity end
        if totalAvail < qty then
            return { accepted = false, reason = "npc_stock_insufficient" }
        end
        local intrinsic = BarterEval.ResolveIntrinsicPrice(ft, avail[1].item, request.fallbackPrice or 12)
        local unitPrice = math.max(1, math.floor(intrinsic * BarterEval.DEFAULT_BASE_MARGIN_BUY + 0.5))
        buyTotal = buyTotal + (unitPrice * qty)
        buyPlan[#buyPlan + 1] = { fullType = ft, quantity = qty, avail = avail }
    end

    -- 2. Validate sell rows (from player -> NPC real inventory)
    local sellPlan = {}
    local sellTotal = 0
    local fulfilledUrgentNeed = false
    local fulfilledUpgrade = false
    for i = 1, #sellRows do
        local row = sellRows[i]
        local ft = tostring(row.fullType or "")
        local qty = math.max(0, math.floor(safeNum(row.quantity, 0)))
        if ft == "" or qty <= 0 then
            return { accepted = false, reason = "invalid_sell_row" }
        end
        local sample = findPlayerItemByType(pInv, ft)
        if not sample then
            return { accepted = false, reason = "player_item_missing" }
        end
        local eval = BarterEval.EvaluateSurvivorOffer(actorState, ft, sample, {
            fallbackPrice = request.fallbackPrice or 12,
        })
        if not eval.accepted then
            return { accepted = false, reason = eval.refusedReason or "offer_refused" }
        end
        if eval.isUrgentNeed then fulfilledUrgentNeed = true end
        if eval.isUpgrade then fulfilledUpgrade = true end
        sellTotal = sellTotal + (eval.unitPrice * qty)
        sellPlan[#sellPlan + 1] = { fullType = ft, quantity = qty, eval = eval }
    end

    -- 3. Validate cash balance (netTotal > 0: player pays cash; netTotal < 0: NPC pays up to pocketCash,
    --    or player accepts pure item-for-item swap if request.allowUnevenSwap == true).
    local pocketCash = ensurePocketCash(record)
    local netTotal = buyTotal - sellTotal
    if netTotal > 0 and playerCashCount(pInv) < netTotal then
        return { accepted = false, reason = "insufficient_money" }
    end
    local npcCashOut = 0
    if netTotal < 0 then
        local owed = math.abs(netTotal)
        if pocketCash < owed then
            if request.allowUnevenSwap == true then
                npcCashOut = pocketCash
            else
                return { accepted = false, reason = "npc_pocket_cash_insufficient" }
            end
        else
            npcCashOut = owed
        end
    end

    -- 4. Execute transfers directly against real PNC.Inventory & player ItemContainer
    local adoptedUpgrades = {}
    local squad = squadMembersFor(record)
    for i = 1, #sellPlan do
        local sp = sellPlan[i]
        for _ = 1, sp.quantity do
            local pItem = findPlayerItemByType(pInv, sp.fullType)
            if pItem then
                local cond = type(pItem.getCondition) == "function" and tonumber(pItem:getCondition()) or nil
                pInv:Remove(pItem)
                local spec = { type = sp.fullType, stack = 1, cond = cond }
                -- Shared squad gear adoption for upgrades; otherwise place into NPC's own inventory.
                local adopted, recipient, kind = false, nil, nil
                if sp.eval.isUpgrade and type(PNC.Inventory.ReconcileSquadLoadout) == "function" then
                    adopted, recipient, kind = PNC.Inventory.ReconcileSquadLoadout(
                        squad, spec, "survivor_barter_upgrade", {
                            addToRecipientInventory = true,
                            minDeltaRatio = BarterEval.UPGRADE_MIN_DELTA_RATIO,
                        }
                    )
                end
                if adopted and recipient then
                    adoptedUpgrades[#adoptedUpgrades + 1] = {
                        npcID = recipient.id,
                        fullType = sp.fullType,
                        kind = kind,
                    }
                else
                    PNC.Inventory.AddItems(record, { spec }, "root", "survivor_barter_in")
                end
            end
        end
    end

    -- Transfer bought surplus from NPC real inventory -> player
    for i = 1, #buyPlan do
        local bp = buyPlan[i]
        local remaining = bp.quantity
        for j = 1, #bp.avail do
            if remaining <= 0 then break end
            local slot = bp.avail[j]
            local take = math.min(remaining, slot.quantity)
            if take >= slot.totalQuantity then
                PNC.Inventory.RemoveItems(record, { slot.itemId }, "survivor_barter_out")
            else
                local it = inv.items[slot.itemId]
                if it then
                    it.stack = math.max(1, (tonumber(it.stack) or 1) - take)
                end
            end
            for _ = 1, take do
                if type(pInv.AddItem) == "function" then
                    pInv:AddItem(bp.fullType)
                end
            end
            remaining = remaining - take
        end
    end

    -- Settle pocket cash
    if netTotal > 0 then
        adjustPlayerCash(pInv, -netTotal)
        record.runtime.barterPocketCash = pocketCash + netTotal
    elseif npcCashOut > 0 then
        adjustPlayerCash(pInv, npcCashOut)
        record.runtime.barterPocketCash = math.max(0, pocketCash - npcCashOut)
    end

    -- Clear pack-full scavenge cooldown & reconcile NPC loadout
    if PNC.BehaviorLoot and type(PNC.BehaviorLoot.ClearPackFullCooldown) == "function" then
        PNC.BehaviorLoot.ClearPackFullCooldown(record)
    elseif type(record.runtime) == "table" then
        record.runtime.scavengePackFullUntil = nil
    end
    if type(PNC.Inventory.ReconcileBestLoadout) == "function" then
        PNC.Inventory.ReconcileBestLoadout(record, "survivor_barter_post")
    end
    if PNC.Equipment and type(PNC.Equipment.RefreshLiveVisuals) == "function" then
        pcall(PNC.Equipment.RefreshLiveVisuals, record)
    end

    -- Bounded social gratitude bump when fulfilling urgent need or gear upgrade (12h cooldown)
    local gratitudeApplied = false
    if (fulfilledUrgentNeed or fulfilledUpgrade) then
        local nowH = worldAgeHours()
        local lastAt = safeNum(record.runtime.lastBarterGratitudeAt, -999)
        if (nowH - lastAt) >= Barter.GRATITUDE_COOLDOWN_HOURS then
            record.runtime.lastBarterGratitudeAt = nowH
            gratitudeApplied = true
            local social = PsychopatzCore and PsychopatzCore.Social or nil
            if social and type(social.RecordInteraction) == "function" then
                pcall(social.RecordInteraction, record.id, "player:local", {
                    approvalDelta = fulfilledUrgentNeed and 8 or 4,
                    trustDelta = fulfilledUrgentNeed and 5 or 2,
                    reason = fulfilledUrgentNeed and "barter_urgent_need" or "barter_gear_upgrade",
                })
            end
        end
    end

    local snapshot = Barter.BuildSnapshot(player, record, { fallbackPrice = request.fallbackPrice })
    return {
        accepted = true,
        npcID = tostring(record.id),
        buyTotal = buyTotal,
        sellTotal = sellTotal,
        netTotal = netTotal,
        npcCashOut = npcCashOut,
        adoptedUpgrades = adoptedUpgrades,
        gratitudeApplied = gratitudeApplied,
        snapshot = snapshot,
    }
end

local function sendToPlayer(player, command, payload)
    if PNC.Network and type(PNC.Network.SendToPlayer) == "function" then
        return PNC.Network.SendToPlayer(player, command, payload)
    end
    local transport = PsychopatzCore and PsychopatzCore.Transport or nil
    if transport and type(transport.SendToClient) == "function" then
        local modID = (PNC.Const and PNC.Const.MODULE) or "ProjectHoomans"
        return transport.SendToClient(player, modID, command, payload)
    end
    return false
end

local router = PNC.ServerCommandRouter
if router and type(router.Register) == "function" then
    router.Register(Barter.CMD_REQUEST, function(player, args)
        local npcID = tostring(args and args.npcID or "")
        local snap, err = Barter.BuildSnapshot(player, npcID)
        sendToPlayer(player, Barter.CMD_SNAPSHOT, {
            ok = snap ~= nil,
            npcID = npcID,
            snapshot = snap,
            reason = err,
        })
    end)

    router.Register(Barter.CMD_COMMIT, function(player, args)
        local res = Barter.Commit(player, args)
        sendToPlayer(player, Barter.CMD_RESULT, res)
    end)
end

return Barter
