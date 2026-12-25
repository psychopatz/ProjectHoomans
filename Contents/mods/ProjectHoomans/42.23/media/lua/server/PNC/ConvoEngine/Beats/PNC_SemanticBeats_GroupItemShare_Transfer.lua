-- Share willingness, authoritative inventory transfer, handover animations, and relationship gains.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Match = require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_GroupItemShare_Match"

local Transfer = {}

function Transfer.EvaluateShareWillingness(donor, recipient, needKind, intensity, donorItemCount)
    local rel = Match.getPairRelationship(donor, recipient)
    local approval = tonumber(rel and rel.approval) or 0
    local state = string.lower(tostring(rel and rel.state or ""))
    local _, kinKind = Match.ResolveKinshipAddress(donor, recipient, rel)
    local isFamily = (kinKind == "parent_to_child" or kinKind == "child_to_parent"
        or kinKind == "spouse" or kinKind == "sibling" or kinKind == "family")

    if state == "enemy" or state == "rival" or approval < -25 then
        return 0.0
    end

    local donorOwn = (needKind == "eat" and Match.readNeed(donor, "hunger"))
        or (needKind == "drink" and Match.readNeed(donor, "thirst"))
        or (needKind == "bleed" and ((donor.health and donor.health.bleeding == true) and 0.8 or 0))
        or 0
    if donorOwn >= 0.70 and (tonumber(donorItemCount) or 1) <= 1 and not isFamily then
        return 0.0
    end

    local prob = 0.35
    if isFamily then
        prob = prob + 0.45
    elseif state == "friend" or approval >= 40 then
        prob = prob + 0.25
    elseif approval >= 15 then
        prob = prob + 0.12
    elseif approval < 0 then
        prob = prob - 0.20
    end

    local pers = (donor.social and donor.social.personality) or donor.personality or {}
    local compassion = tonumber(pers.compassion) or 0.5
    local materialism = tonumber(pers.materialism) or 0.5
    local loyalty = tonumber(pers.loyalty) or 0.5
    prob = prob + (compassion - 0.5) * 0.35 + (loyalty - 0.5) * 0.15 - (materialism - 0.5) * 0.30

    local traits = type(donor.traits) == "table" and donor.traits or nil
    if traits then
        if traits.Generous == true or traits.Empathetic == true then prob = prob + 0.20 end
        if traits.Selfish == true or traits.Greedy == true then prob = prob - 0.25 end
    end

    if intensity == "critical" then prob = prob + 0.20 end
    if (tonumber(donorItemCount) or 1) >= 2 then
        prob = prob + 0.18
    elseif donorOwn >= 0.45 and not isFamily then
        prob = prob - 0.22
    end

    if prob < 0 then prob = 0 end
    if prob > 0.98 then prob = 0.98 end
    return prob
end

local function cloneItemSpecForTransfer(item, fullType)
    local spec = {
        type = fullType,
        fullType = fullType,
        stack = 1,
    }
    for k, v in pairs(item) do
        if k ~= "id" and k ~= "itemID" and k ~= "container" and k ~= "stack" and k ~= "count" and k ~= "type" and k ~= "fullType" then
            spec[k] = v
        end
    end
    return spec
end

local function removeMaterializedItem(body, fullType)
    if not body or type(body.getInventory) ~= "function" then return end
    local okInv, inv = pcall(body.getInventory, body)
    if not okInv or not inv or type(inv.FindAndReturn) ~= "function" then return end
    local okFound, liveItem = pcall(inv.FindAndReturn, inv, fullType)
    if okFound and liveItem and type(inv.Remove) == "function" then
        pcall(inv.Remove, inv, liveItem)
    end
end

function Transfer.transferSharedItem(donor, recipient, entry, reason)
    local item = type(entry) == "table" and entry.item or entry
    if type(item) ~= "table" then return false, "invalid_item" end
    local invSvc = PNC and PNC.Inventory
    local reg = PNC and PNC.Registry
    local fullType = tostring(item.type or item.fullType or item.itemType or "")
    if fullType == "" then return false, "missing_full_type" end
    local itemID = (type(entry) == "table" and entry.itemID) or item.id or item.itemID
    local txReason = tostring(reason or "provision_teammate_share")
    local spec = cloneItemSpecForTransfer(item, fullType)
    local donorBody = reg and type(reg.GetLiveZombie) == "function" and reg.GetLiveZombie(donor.id) or nil
    local recipBody = reg and type(reg.GetLiveZombie) == "function" and reg.GetLiveZombie(recipient.id) or nil

    local removed = false
    local removeReason = "remove_failed"
    if invSvc and type(invSvc.RemoveItems) == "function" and itemID ~= nil then
        local okCall, okRem, rsn = pcall(invSvc.RemoveItems, donor, { itemID }, txReason)
        removed = okCall == true and okRem == true
        removeReason = tostring(rsn or (okCall and "remove_failed" or okRem))
    elseif type(donor.inventory) == "table" then
        local list = type(donor.inventory.items) == "table" and donor.inventory.items or donor.inventory
        for k, v in pairs(list) do
            if v == item or (itemID ~= nil and type(v) == "table" and (v.id == itemID or v.itemID == itemID)) then
                if type(k) == "number" then table.remove(list, k) else list[k] = nil end
                removed = true
                break
            end
        end
    end
    if not removed then
        return false, removeReason
    end

    local added = false
    local addReason = "add_failed"
    if invSvc and type(invSvc.AddItemsAndSync) == "function" then
        local okCall, okAdd, rsn = pcall(invSvc.AddItemsAndSync, recipient, recipBody, { spec }, "root", txReason)
        added = okCall == true and okAdd == true
        addReason = tostring(rsn or (okCall and "add_failed" or okAdd))
    elseif invSvc and type(invSvc.AddItems) == "function" then
        local okCall, okAdd, rsn = pcall(invSvc.AddItems, recipient, { spec }, "root", txReason)
        added = okCall == true and okAdd == true
        addReason = tostring(rsn or (okCall and "add_failed" or okAdd))
    else
        recipient.inventory = recipient.inventory or { items = {} }
        local list = type(recipient.inventory.items) == "table" and recipient.inventory.items or recipient.inventory
        list[#list + 1] = spec
        added = true
    end

    if not added then
        if invSvc and type(invSvc.AddItems) == "function" then
            pcall(invSvc.AddItems, donor, { spec }, "root", txReason .. "_rollback")
        end
        return false, addReason
    end

    removeMaterializedItem(donorBody, fullType)
    if reg and type(reg.MarkDirty) == "function" then
        pcall(reg.MarkDirty, donor, "inventory")
        pcall(reg.MarkDirty, recipient, "inventory")
    end
    return true, "transferred"
end

local function faceEachOther(bodyA, recA, bodyB, recB)
    if bodyA and recB and type(bodyA.faceLocation) == "function" then
        pcall(bodyA.faceLocation, bodyA, tonumber(recB.x) or 0, tonumber(recB.y) or 0)
    end
    if bodyB and recA and type(bodyB.faceLocation) == "function" then
        pcall(bodyB.faceLocation, bodyB, tonumber(recA.x) or 0, tonumber(recA.y) or 0)
    end
end

local function isActivelyMoving(rec)
    local nav = type(rec) == "table" and type(rec.runtime) == "table"
        and type(rec.runtime.localNavigation) == "table"
        and rec.runtime.localNavigation or nil
    return nav ~= nil and nav.nativeActive == true
end

function Transfer.playHandoverScenes(donor, recipient, fullType)
    local donorLocked = Match.isPoseLocked(donor) or isActivelyMoving(donor)
    local recipLocked = Match.isPoseLocked(recipient) or isActivelyMoving(recipient)
    if donorLocked and recipLocked then
        return
    end
    local scenes = PNC and PNC.AnimationScenes
    local reg = PNC and PNC.Registry
    local donorBody = reg and type(reg.GetLiveZombie) == "function" and reg.GetLiveZombie(donor.id) or nil
    local recipBody = reg and type(reg.GetLiveZombie) == "function" and reg.GetLiveZombie(recipient.id) or nil

    local medInternal = PNC and PNC.MedicalCareExecutor and PNC.MedicalCareExecutor.Internal or nil
    if not donorLocked and not recipLocked
        and medInternal and type(medInternal.AlignCloseContact) == "function"
        and donorBody and recipBody
    then
        medInternal.AlignCloseContact(donor, donorBody, recipient, recipBody, 0.60)
        faceEachOther(donorBody, donor, recipBody, recipient)
    end

    if scenes and type(scenes.Request) == "function" then
        if not donorLocked then
            pcall(scenes.Request, donor, donorBody, "social.item_share_give", {
                reason = "group_item_share",
                propPrimary = fullType,
                propSecondary = fullType,
            })
        end
        if not recipLocked then
            pcall(scenes.Request, recipient, recipBody, "social.item_share_receive", {
                reason = "group_item_share",
                propPrimary = fullType,
                propSecondary = fullType,
            })
        end
    else
        donor.runtime = donor.runtime or {}
        donor.runtime.sceneActionProps = { primary = fullType, secondary = fullType }
        recipient.runtime = recipient.runtime or {}
        recipient.runtime.sceneActionProps = { primary = fullType, secondary = fullType }
        if scenes and type(scenes.Start) == "function" then
            pcall(scenes.Start, donor, donorBody, "social.item_share_give")
            pcall(scenes.Start, recipient, recipBody, "social.item_share_receive")
        end
    end
end

function Transfer.applyShareRelationshipGain(donor, recipient, intensity, now)
    local relSvc = PNC and PNC.Relationships
    if not relSvc or type(relSvc.ApplyConversationEffect) ~= "function" then return end
    local worldHours = PNC.Core and type(PNC.Core.NowWorldAgeHours) == "function"
        and PNC.Core.NowWorldAgeHours() or 0
    local isCrit = intensity == "critical"
    pcall(relSvc.ApplyConversationEffect, tostring(recipient.id), "npc:" .. tostring(donor.id), {
        approval = isCrit and 6 or 4,
        respect = isCrit and 4 or 3,
        familiarity = 2,
        memoryType = "shared_essential_item",
        interactionType = "shared_essential_item",
        tags = { social = true, item_share = true, gratitude = true },
    }, {
        worldAgeHours = worldHours,
        sourceSystem = "group_item_share",
        eventID = "share_recv:" .. tostring(recipient.id) .. ":" .. tostring(donor.id) .. ":" .. tostring(math.floor(now)),
    })
    pcall(relSvc.ApplyConversationEffect, tostring(donor.id), "npc:" .. tostring(recipient.id), {
        approval = 2,
        respect = 1,
        familiarity = 1,
        memoryType = "helped_teammate_with_item",
        interactionType = "helped_teammate_with_item",
        tags = { social = true, item_share = true },
    }, {
        worldAgeHours = worldHours,
        sourceSystem = "group_item_share",
        eventID = "share_give:" .. tostring(donor.id) .. ":" .. tostring(recipient.id) .. ":" .. tostring(math.floor(now)),
    })
end

return Transfer
