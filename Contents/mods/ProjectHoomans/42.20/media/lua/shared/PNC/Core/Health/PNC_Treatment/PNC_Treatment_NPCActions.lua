PNC = PNC or {}
PNC.Treatment = PNC.Treatment or {}
PNC.Treatment.Internal = PNC.Treatment.Internal or {}

local Treatment = PNC.Treatment
local Internal = Treatment.Internal
local Skills = PNC.Skills

local function audit(record, eventName, route, status, reason, actorId,
    targetId, partId, itemType, mode, firstAidLevel)
    if Internal.LogDebug then
        Internal.LogDebug(record, eventName, route, status, reason,
            actorId, targetId, partId, itemType, mode, firstAidLevel)
    end
end

local function isDirtyDressingType(fullType)
    local lower = string.lower(tostring(fullType or ""))
    return string.find(lower, "dirty", 1, true) ~= nil
end

local function isCorpseObject(obj)
    if not obj then return false end
    if type(instanceof) == "function" then
        local ok, matched = pcall(instanceof, obj, "IsoDeadBody")
        if ok and matched == true then return true end
    end
    if obj.isDeadBody == true then return true end
    local nameFn = obj.getObjectName or obj.getName
    if type(nameFn) == "function" then
        local ok, name = pcall(nameFn, obj)
        local lo = ok and string.lower(tostring(name or "")) or ""
        return lo == "corpse" or lo == "isodeadbody"
    end
    return false
end

local function findNearbyCorpseContainer(actor, body, radius)
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell or type(cell.getGridSquare) ~= "function" then return nil end
    local ox = body and type(body.getX) == "function" and tonumber(body:getX()) or tonumber(actor and actor.x)
    local oy = body and type(body.getY) == "function" and tonumber(body:getY()) or tonumber(actor and actor.y)
    local oz = body and type(body.getZ) == "function" and tonumber(body:getZ()) or tonumber(actor and actor.z) or 0
    if ox == nil or oy == nil then return nil end
    local bx, by, bz = math.floor(ox), math.floor(oy), math.floor(oz)
    local r = math.max(1, math.min(6, math.floor(tonumber(radius) or 4)))
    local bestContainer, bestDistSq = nil, nil

    local function checkList(list, dSq)
        if not list then return end
        local count = type(list.size) == "function" and list:size() or (type(list) == "table" and #list or 0)
        local isJava = type(list.size) == "function" and type(list.get) == "function"
        local startIdx = isJava and 0 or 1
        local endIdx = isJava and (count - 1) or count
        for i = startIdx, endIdx do
            local obj = isJava and list:get(i) or list[i]
            if isCorpseObject(obj) and type(obj.getContainer) == "function" then
                local ok, cont = pcall(obj.getContainer, obj)
                if ok and cont and type(cont.AddItem) == "function" then
                    if not bestDistSq or dSq < bestDistSq then
                        bestContainer, bestDistSq = cont, dSq
                    end
                    return
                end
            end
        end
    end

    for dx = -r, r do
        for dy = -r, r do
            local dSq = dx * dx + dy * dy
            if dSq <= r * r and (not bestDistSq or dSq < bestDistSq) then
                local sq = cell:getGridSquare(bx + dx, by + dy, bz)
                if sq then
                    if type(sq.getStaticMovingObjects) == "function" then
                        checkList(sq:getStaticMovingObjects(), dSq)
                    end
                    if not bestDistSq or dSq < bestDistSq then
                        if type(sq.getObjects) == "function" then
                            checkList(sq:getObjects(), dSq)
                        end
                    end
                end
            end
        end
    end
    return bestContainer
end

-- Unified removed-dressing handler (used by both bandage swaps and healed
-- dressing removal): disposes dirty rags/bandages onto a nearby zombie corpse
-- so PZ's corpse decay garbage-collects them automatically; falls back to NPC
-- inventory for clean items or when no corpse is nearby.
function Treatment.DisposeRemovedDressing(actor, fullType, body)
    if not actor or not fullType or tostring(fullType) == ""
        or tostring(fullType) == "PNC.AbstractMedical"
    then
        return false, "no_item"
    end
    local registry = PNC.Registry
    body = body or (registry and registry.GetLiveZombie and registry.GetLiveZombie(actor.id)) or nil
    if isDirtyDressingType(fullType) then
        local corpseCont = findNearbyCorpseContainer(actor, body, 4)
        if corpseCont then
            local okAdd, addedItem = pcall(corpseCont.AddItem, corpseCont, tostring(fullType))
            if okAdd and addedItem ~= nil then
                if type(isServer) == "function" and isServer() == true
                    and type(sendAddItemToContainer) == "function"
                then
                    pcall(sendAddItemToContainer, corpseCont, addedItem)
                end
                return true, "disposed_on_corpse"
            end
        end
    end
    local inventory = PNC.Inventory
    if not inventory or not inventory.AddItems then return false, "inventory_unavailable" end
    local ok, _, ids = inventory.AddItems(actor, { { type = fullType, stack = 1 } }, "root", "removed_dressing")
    if not ok or not ids or not ids[1] then return false, "add_failed" end
    if body and inventory.MaterializeItem then
        inventory.MaterializeItem(actor, body, ids[1])
    end
    return true, "returned_to_inventory"
end

local function returnDressing(actor, fullType)
    return Treatment.DisposeRemovedDressing(actor, fullType, nil)
end

function Treatment.TryNPCMedicalTreatment(actorRecord, targetRecord,
    partId, options)
    local policy
    local supply
    local applied
    local reason
    local consumed
    local undo
    local firstAid
    local resultLabel
    options = type(options) == "table" and options or {}
    local route = actorRecord == targetRecord and "npc_self" or "npc_assist"
    local debugRecord = targetRecord or actorRecord
    if not Internal.IsAuthority() then
        audit(debugRecord, "complete", route, "rejected", "not_authority",
            actorRecord and actorRecord.id,
            targetRecord and targetRecord.id, partId)
        return false, "not_authority"
    end
    if not actorRecord or actorRecord.alive == false then
        audit(debugRecord, "complete", route, "rejected", "actor_missing",
            actorRecord and actorRecord.id,
            targetRecord and targetRecord.id, partId)
        return false, "actor_missing"
    end
    if not targetRecord or targetRecord.alive == false then
        audit(debugRecord, "complete", route, "rejected", "target_missing",
            actorRecord.id, targetRecord and targetRecord.id, partId)
        return false, "target_missing"
    end
    policy = Treatment.GetNPCMedicalPolicy(actorRecord, options)
    if policy.requiresItem then
        supply = Internal.FindNPCBandage(actorRecord, options.bandageType)
        if not supply then
            audit(targetRecord, "complete", route, "rejected",
                "missing_bandage", actorRecord.id, targetRecord.id, partId)
            return false, "missing_bandage"
        end
        consumed, undo = Internal.ConsumeNPCBandage(
            actorRecord,
            supply,
            options.consumeReason or "npc_medical_treatment")
        if not consumed then
            audit(targetRecord, "complete", route, "rejected",
                "bandage_consumption_failed", actorRecord.id,
                targetRecord.id, partId, supply.fullType)
            return false, "bandage_consumption_failed"
        end
    end
    firstAid = Treatment.GetNPCFirstAidLevel(actorRecord)
    local returnedItem
    applied, reason, returnedItem = Treatment.ApplyBandage(targetRecord, partId, {
        bandageType = supply and supply.fullType or policy.bandageType,
        virtualDressing = not policy.requiresItem,
        bandageName = supply and supply.displayName or policy.bandageName,
        firstAidLevel = firstAid,
        diagnosticRoute = route,
        diagnosticActorId = actorRecord.id,
        syncEvent = options.syncEvent
            or (actorRecord == targetRecord and "self_bandaged"
                or "npc_treated"),
        broadcast = false,
    })
    if not applied then
        if undo then undo() end
        audit(targetRecord, "complete", route, "rejected", reason,
            actorRecord.id, targetRecord.id, partId,
            supply and supply.fullType or policy.bandageType,
            policy.mode, firstAid)
        return false, reason
    end
    if policy.requiresItem then
        returnDressing(actorRecord, returnedItem)
        if PNC.ProvisionScheduler and PNC.ProvisionScheduler.MarkDirty then
            PNC.ProvisionScheduler.MarkDirty(actorRecord, "bandage", 0)
        end
    end
    if Skills and Skills.AddXP then
        Skills.AddXP(actorRecord, "FirstAid", 1)
    end
    if PNC.Network and PNC.Network.BroadcastRecord then
        PNC.Network.BroadcastRecord(targetRecord, options.syncEvent
            or (actorRecord == targetRecord and "self_bandaged"
                or "npc_treated"))
    end
    resultLabel = supply and supply.displayName or policy.bandageName
    audit(targetRecord, "complete", route, "applied", "bandaged",
        actorRecord.id, targetRecord.id, partId,
        supply and supply.fullType or policy.bandageType,
        policy.mode, firstAid)
    return true, resultLabel
end

local Dressing = require "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Dressing"

function Treatment.GetNPCSplintPlan(record, partId)
    local body = record and record.health and record.health.body
    local wound = body and body.wounds and body.wounds[partId]
    if not wound or wound.type ~= "fracture" or wound.splinted or wound.stitched
        or partId == "Head" or partId == "Torso_Upper" or partId == "Torso_Lower" then return nil end
    local support, fabric
    for _, item in pairs(record.inventory and record.inventory.items or {}) do
        if item.id and (tonumber(item.stack) or 1) > 0 then
            if item.type == "Base.Splint" then
                return { itemID = item.id, fullType = item.type, displayName = Internal.BandageDisplayName(item.type) }
            elseif item.type == "Base.RippedSheets" then
                fabric = item.id
            elseif Dressing.IsSplintSupport(item.type) then
                support = item
            end
        end
    end
    if support and fabric then
        return {
            itemID = support.id, fullType = support.type, fabricID = fabric,
            displayName = Internal.BandageDisplayName(support.type),
        }
    end
end

function Treatment.TryNPCSplint(record, partId)
    if not Internal.IsAuthority() or not record or record.alive == false then return false, "invalid_actor" end
    local plan = Treatment.GetNPCSplintPlan(record, partId)
    if not plan then return false, "missing_splint" end
    local ok, undoSupport = Internal.ConsumeNPCBandage(record, plan, "npc_splint_support", "SPLINT")
    if not ok then return false, "splint_consumption_failed" end
    local undoFabric
    if plan.fabricID then
        ok, undoFabric = Internal.ConsumeNPCBandage(record, { itemID = plan.fabricID }, "npc_splint_fabric", "SPLINT")
        if not ok then
            if undoSupport then undoSupport() end
            return false, "splint_consumption_failed"
        end
    end
    local applied, reason = PNC.NPCWounds.Splint(record, partId, PNC.Core.Now(), {
        firstAidLevel = Treatment.GetNPCFirstAidLevel(record), splintItem = plan.fullType,
        splintType = not plan.fabricID and plan.fullType or nil,
    })
    if not applied then
        if undoFabric then undoFabric() end
        if undoSupport then undoSupport() end
        return false, reason
    end
    if PNC.Network and PNC.Network.BroadcastRecord then PNC.Network.BroadcastRecord(record, "splinted") end
    return true, reason
end

local function isPlayerOwnedActor(actorRecord)
    if Treatment.IsPlayerOwnedNPC then
        return Treatment.IsPlayerOwnedNPC(actorRecord) == true
    end
    return type(actorRecord) == "table" and (actorRecord.recruited == true
        or actorRecord.colonyOwned == true
        or actorRecord.ownerOnlineID ~= nil
        or (actorRecord.ownerUsername ~= nil and tostring(actorRecord.ownerUsername) ~= ""))
end

function Treatment.CanNPCExtractForeignBody(actorRecord)
    if not actorRecord then return false end
    if not isPlayerOwnedActor(actorRecord) then return true end
    return Treatment.HasNPCSurgicalTool
        and Treatment.HasNPCSurgicalTool(actorRecord, "tweezers") == true
        or false
end

-- Unified Build 42 wound-treatment step resolver shared by self-treatment and
-- MedicalCareExecutor. Player-owned colonists strictly require tools (tweezers,
-- suture needle, disinfectant, splint, bandage); AI-owned NPCs perform surgical
-- steps without tool gates so lodged bullets/glass/deep wounds/fractures heal.
function Treatment.ResolveNextAction(actorRecord, targetRecord, partId, options)
    options = type(options) == "table" and options or {}
    if not actorRecord or not targetRecord or not partId then return nil, "invalid_args" end
    local body = targetRecord.health and targetRecord.health.body or nil
    local wound = body and body.wounds and body.wounds[tostring(partId)] or nil
    if not wound or wound.dressingHealed == true then return nil, "wound_missing" end

    local aiOwned = not isPlayerOwnedActor(actorRecord)
    local missingTool = nil

    -- 1. Lodged bullet extraction (must precede stitching & permanent bandaging)
    if wound.haveBullet == true then
        if aiOwned then
            return {
                action = "remove_bullet",
                requiresItem = false,
                fullType = "Base.Tweezers",
                displayName = "Remove Bullet",
                reusable = true,
            }
        end
        local tool = Treatment.FindNPCSurgicalTool and Treatment.FindNPCSurgicalTool(actorRecord, "tweezers") or nil
        if tool then
            return {
                action = "remove_bullet",
                requiresItem = false,
                toolType = tool.fullType,
                fullType = tool.fullType,
                displayName = "Remove Bullet (" .. tostring(tool.displayName) .. ")",
                reusable = true,
            }
        end
        missingTool = "missing_tweezers"
        if wound.bandaged == true and wound.bandageDirty ~= true then
            return nil, "missing_tweezers"
        end
    end

    -- 2. Lodged glass shard extraction
    if wound.haveGlass == true then
        if aiOwned then
            return {
                action = "remove_glass",
                requiresItem = false,
                fullType = "Base.Tweezers",
                displayName = "Remove Glass",
                reusable = true,
            }
        end
        local tool = Treatment.FindNPCSurgicalTool and Treatment.FindNPCSurgicalTool(actorRecord, "tweezers") or nil
        if tool then
            return {
                action = "remove_glass",
                requiresItem = false,
                toolType = tool.fullType,
                fullType = tool.fullType,
                displayName = "Remove Glass (" .. tostring(tool.displayName) .. ")",
                reusable = true,
            }
        end
        missingTool = "missing_tweezers"
        if wound.bandaged == true and wound.bandageDirty ~= true then
            return nil, "missing_tweezers"
        end
    end

    -- 3. Disinfect infected unbandaged wounds (optional for player-owned if none carried)
    local isInfected = wound.infectedWound == true or (tonumber(wound.woundInfectionLevel) or 0) >= 0.5
    if isInfected and (tonumber(wound.alcoholLevel) or 0) < 0.5 and wound.bandaged ~= true then
        if aiOwned then
            return {
                action = "disinfect",
                requiresItem = false,
                fullType = "Base.Disinfectant",
                displayName = "Disinfect Wound",
            }
        end
        local dis = Treatment.FindNPCSurgicalTool and Treatment.FindNPCSurgicalTool(actorRecord, "disinfectant") or nil
        if dis then
            return {
                action = "disinfect",
                requiresItem = true,
                itemID = dis.itemID,
                fullType = dis.fullType,
                displayName = dis.displayName,
            }
        end
    end

    -- 4. Stitch clean deep wounds (after foreign body removal)
    local isDeep = wound.deepWounded == true or wound.type == "deep_wound"
    if isDeep and wound.stitched ~= true
        and wound.haveBullet ~= true and wound.haveGlass ~= true
        and wound.bandaged ~= true
    then
        if aiOwned then
            return {
                action = "stitch",
                requiresItem = false,
                fullType = "Base.SutureNeedle",
                displayName = "Stitch Wound",
            }
        end
        local sut = Treatment.FindNPCSurgicalTool and Treatment.FindNPCSurgicalTool(actorRecord, "suture") or nil
        if sut then
            return {
                action = "stitch",
                requiresItem = true,
                itemID = sut.itemID,
                fullType = sut.fullType,
                displayName = sut.displayName,
            }
        end
    end

    -- 5. Splint limb fractures
    local validSplintPart = partId ~= "Head" and partId ~= "Torso_Upper" and partId ~= "Torso_Lower"
    if (wound.type == "fracture" or wound.fractured == true)
        and wound.splinted ~= true and validSplintPart
    then
        if aiOwned then
            return {
                action = "splint",
                requiresItem = false,
                fullType = "Base.Splint",
                displayName = "Splint",
                useSplint = true,
            }
        end
        local sp = Treatment.GetNPCSplintPlan and Treatment.GetNPCSplintPlan(actorRecord, partId) or nil
        if sp then
            sp.action = "splint"
            sp.requiresItem = true
            sp.useSplint = true
            return sp
        end
    end

    -- 6. Bandage / swap dirty dressing (includes emergency pressure bandage when player-owned lacks tweezers)
    if wound.bandaged ~= true or wound.bandageDirty == true then
        local bp = Treatment.GetNPCBandagePlan and Treatment.GetNPCBandagePlan(actorRecord, options) or nil
        if bp then
            bp.action = "bandage"
            bp.missingTool = missingTool
            return bp
        end
        return nil, "missing_bandage"
    end

    return nil, missingTool or "no_action_needed"
end

function Treatment.ExecuteResolvedAction(actorRecord, targetRecord, partId, plan, options)
    options = type(options) == "table" and options or {}
    if not Internal.IsAuthority() then return false, "not_authority" end
    if not actorRecord or actorRecord.alive == false then return false, "actor_missing" end
    if not targetRecord or targetRecord.alive == false then return false, "target_missing" end
    if not plan then
        plan = Treatment.ResolveNextAction(actorRecord, targetRecord, partId, options)
    end
    if not plan then return false, "no_treatment_plan" end

    local Wounds = PNC.NPCWounds
    local act = tostring(plan.action or "bandage")
    if act == "bandage" then
        return Treatment.TryNPCMedicalTreatment(actorRecord, targetRecord, partId, options)
    end

    local body = targetRecord.health and targetRecord.health.body or nil
    local wound = body and body.wounds and body.wounds[tostring(partId)] or nil
    if not wound then return false, "wound_missing" end

    if act == "remove_bullet" or act == "remove_glass" then
        -- Unwrap any temporary pressure dressing before extracting foreign body.
        if wound.bandaged == true and Wounds and Wounds.RemoveBandage then
            local remOk, _, recovered = Wounds.RemoveBandage(targetRecord, partId)
            if remOk and recovered and Treatment.RequiresNPCMedicalItem
                and Treatment.RequiresNPCMedicalItem(actorRecord)
            then
                Treatment.DisposeRemovedDressing(actorRecord, recovered, nil)
            end
        end
        local fn = act == "remove_bullet" and Wounds.RemoveBullet or Wounds.RemoveGlass
        if type(fn) ~= "function" then return false, "surgical_unavailable" end
        local ok, reason = fn(targetRecord, partId)
        if not ok then return false, reason end
        if Skills and Skills.AddXP then Skills.AddXP(actorRecord, "FirstAid", 2) end
        if PNC.Network and PNC.Network.BroadcastRecord then
            PNC.Network.BroadcastRecord(targetRecord, reason)
        end
        return true, reason
    end

    if act == "disinfect" then
        local undo
        if plan.requiresItem == true and plan.itemID then
            local consumed
            consumed, undo = Internal.ConsumeNPCBandage(actorRecord, plan, "npc_disinfect", "DISINFECT")
            if not consumed then return false, "disinfect_consumption_failed" end
        end
        local ok, reason = Wounds.Disinfect(targetRecord, partId, { alcoholStrength = 2.5 })
        if not ok then
            if undo then undo() end
            return false, reason
        end
        if Skills and Skills.AddXP then Skills.AddXP(actorRecord, "FirstAid", 1) end
        if PNC.Network and PNC.Network.BroadcastRecord then
            PNC.Network.BroadcastRecord(targetRecord, "disinfected")
        end
        return true, "disinfected"
    end

    if act == "stitch" then
        local undo
        if plan.requiresItem == true and plan.itemID then
            local consumed
            consumed, undo = Internal.ConsumeNPCBandage(actorRecord, plan, "npc_stitch", "STITCH")
            if not consumed then return false, "stitch_consumption_failed" end
        end
        local ok, reason = Wounds.Stitch(targetRecord, partId, PNC.Core.Now(), { removeGlass = false })
        if not ok then
            if undo then undo() end
            return false, reason
        end
        if Skills and Skills.AddXP then Skills.AddXP(actorRecord, "FirstAid", 3) end
        if PNC.Network and PNC.Network.BroadcastRecord then
            PNC.Network.BroadcastRecord(targetRecord, "stitched")
        end
        return true, "stitched"
    end

    if act == "splint" then
        if plan.requiresItem == true then
            return Treatment.TryNPCSplint(actorRecord, partId)
        end
        local ok, reason = Wounds.Splint(targetRecord, partId, PNC.Core.Now(), {
            firstAidLevel = Treatment.GetNPCFirstAidLevel(actorRecord),
            splintType = "Base.Splint",
        })
        if not ok then return false, reason end
        if Skills and Skills.AddXP then Skills.AddXP(actorRecord, "FirstAid", 2) end
        if PNC.Network and PNC.Network.BroadcastRecord then
            PNC.Network.BroadcastRecord(targetRecord, "splinted")
        end
        return true, "splinted"
    end

    return false, "unknown_treatment_action"
end

function Treatment.TryNPCBandage(record, partId, options)
    return Treatment.TryNPCMedicalTreatment(record, record, partId, options)
end

return Treatment
