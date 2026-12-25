if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local Barter = PNC.SurvivorBarter
local I = Barter.Internal
local BarterEval, WeatherDressing, CoreInventory, PCUtil =
    I.BarterEval, I.WeatherDressing, I.CoreInventory, I.PCUtil
local worldAgeHours, safeNum, isHostileOrIneligible, buildActorEvalState, ensurePocketCash, squadMembersFor =
    I.worldAgeHours, I.safeNum, I.isHostileOrIneligible, I.buildActorEvalState, I.ensurePocketCash, I.squadMembersFor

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

