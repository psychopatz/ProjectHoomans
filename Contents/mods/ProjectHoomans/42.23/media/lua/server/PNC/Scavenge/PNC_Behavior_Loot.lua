-- Unified, actor-agnostic opportunistic looting behavior.
-- Works identically for player followers (respecting ScavengePolicy + leash)
-- and AI-owned NPCs (mobile scavengers, roamers, raiders/looters).

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

require "PNC/Scavenge/PNC_WorldLoot_Transfer"

PNC = PNC or {}
PNC.BehaviorLoot = PNC.BehaviorLoot or {}

local BehaviorLoot = PNC.BehaviorLoot
local WorldLoot = PNC.WorldLoot

local PICKUP_RANGE_SQ = 4.0 -- 2.0 tiles (covers diagonal adjacent tiles around solid containers)
local DEFAULT_TARGET_TIMEOUT_MS = 8000
local CONTAINER_ORDER_TIMEOUT_MS = 25000
local LOOT_ANIM_DURATION_MS = 650
local PACK_FULL_COOLDOWN_MS = 45000

function BehaviorLoot.ClearPackFullCooldown(record)
    if type(record) == "table" and type(record.runtime) == "table" then
        record.runtime.scavengePackFullUntil = nil
    end
end

local orderDialogueEmitted = {}
local ORDER_DIALOGUE_TTL_MS = 35000

local function claimOrderDialogue(orderId, kind, nowMs)
    if not orderId then return true end
    local key = tostring(orderId) .. ":" .. tostring(kind)
    local prev = orderDialogueEmitted[key]
    if prev and (nowMs - prev) < ORDER_DIALOGUE_TTL_MS then
        return false
    end
    orderDialogueEmitted[key] = nowMs
    for k, ts in pairs(orderDialogueEmitted) do
        if (nowMs - ts) >= ORDER_DIALOGUE_TTL_MS then
            orderDialogueEmitted[k] = nil
        end
    end
    return true
end

local function delegateOrReportFull(record, containerOrder, minWeight, ownerPlayer, leader, nowMs)
    local leaderActor = ownerPlayer or leader
    local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
    if type(containerOrder) == "table" then
        local cLabel = containerOrder.containerName or containerOrder.containerType or "container"
        local oId = containerOrder.orderId
        if type(WorldLoot.FindBestSquadDelegate) == "function" then
            local delegate = WorldLoot.FindBestSquadDelegate(
                record,
                containerOrder.x,
                containerOrder.y,
                containerOrder.z,
                minWeight,
                { orderId = oId }
            )
            if delegate then
                BehaviorLoot.AssignContainerOrder(delegate, {
                    orderId = oId,
                    x = containerOrder.x,
                    y = containerOrder.y,
                    z = containerOrder.z,
                    objectIndex = containerOrder.objectIndex,
                    containerType = containerOrder.containerType,
                    containerName = containerOrder.containerName,
                    filter = containerOrder.filter,
                    requestedBy = containerOrder.requestedBy,
                }, nowMs)
                if beats and type(beats.EmitWorldLootPackFullDelegate) == "function"
                    and claimOrderDialogue(oId, "delegate:" .. tostring(record.id or ""), nowMs)
                then
                    pcall(beats.EmitWorldLootPackFullDelegate, record, delegate, cLabel, leaderActor, nowMs)
                end
                return true, delegate
            end
        end
        if beats and type(beats.EmitWorldLootPackFull) == "function"
            and claimOrderDialogue(oId, "full", nowMs)
        then
            pcall(beats.EmitWorldLootPackFull, record, leaderActor, nowMs)
        end
        return false, nil
    end
    if beats and type(beats.EmitWorldLootPackFull) == "function" then
        pcall(beats.EmitWorldLootPackFull, record, leaderActor, nowMs)
    end
    return false, nil
end

local function formatPolicySummary(policy)
    local wic = PNC.WorldItemCategories
    if wic and type(wic.FormatSummary) == "function" and type(policy) == "table" then
        local s = wic.FormatSummary(policy.categories)
        return s
    end
    return nil
end

local HIGH_CONTAINER_TYPES = {
    fridge = true,
    freezer = true,
    shelves = true,
    shelf = true,
    wardrobe = true,
    locker = true,
    cabinet = true,
    medicine = true,
    overhead = true,
}

local function sceneForTarget(target)
    if type(target) ~= "table" then return "scavenge.loot" end
    if target.kind == "floor" or target.kind == "corpse" then
        return "scavenge.loot_low"
    end
    local cType = target.containerType
    if not cType and target.container and type(target.container.getType) == "function" then
        local ok, v = pcall(target.container.getType, target.container)
        if ok then cType = v end
    end
    if cType and HIGH_CONTAINER_TYPES[string.lower(tostring(cType))] then
        return "scavenge.loot_high"
    end
    return "scavenge.loot"
end

local function clearTarget(record)
    local rt = record and record.runtime or nil
    if rt and rt.lootTarget then
        WorldLoot.ReleaseClaim(rt.lootTarget.targetKey, record.id)
        rt.lootTarget = nil
    end
end

local function clearContainerOrder(record)
    local rt = record and record.runtime or nil
    if rt then
        rt.lootContainerOrder = nil
    end
end

local function isCampedOutsideAnchoredBuilding(record)
    local order = record and record.orderSpec or nil
    if type(order) ~= "table" then return false end
    local campKind = tostring(PNC.Const and PNC.Const.ORDER_CAMP or "camp")
    if tostring(order.kind or "") ~= campKind then return false end
    local scope = string.lower(tostring(order.scope or order.siteScope or ""))
    local anchored = scope == "room"
        or scope == "inside"
        or scope == "building"
        or order.buildingID ~= nil
        or order.campRootBuildingID ~= nil
        or type(order.roomBounds) == "table"
        or type(order.campRootRoomBounds) == "table"
    if not anchored then return false end
    local live = PNC.Registry and PNC.Registry.GetLiveZombie
        and PNC.Registry.GetLiveZombie(record.id) or nil
    local square = live and live.getCurrentSquare and live:getCurrentSquare() or nil
    if not square and type(getCell) == "function" then
        local cell = getCell()
        local x = tonumber(live and live.getX and live:getX() or record.x)
        local y = tonumber(live and live.getY and live:getY() or record.y)
        local z = tonumber(live and live.getZ and live:getZ() or record.z) or 0
        if cell and cell.getGridSquare and x and y then
            square = cell:getGridSquare(math.floor(x), math.floor(y), math.floor(z))
        end
    end
    if not square then return false end
    local query = PNC.TraversalQuery
    if query and type(query.GetInteriorState) == "function" then
        local interior = query.GetInteriorState(square)
        if interior == false then return true end
        if interior == true then return false end
    end
    if type(square.isOutside) == "function" then
        local ok, outside = pcall(square.isOutside, square)
        if ok and outside == true then return true end
    end
    return false
end

local function isBlockedByHigherPriority(record)
    local rt = type(record.runtime) == "table" and record.runtime or nil
    if not rt then return false end
    if rt.inCombat == true or rt.target ~= nil or rt.attackAction ~= nil
        or rt.suicideState ~= nil or rt.incapacitated == true
        or rt.medicalCare ~= nil or rt.workOrderId ~= nil
    then
        return true
    end
    local selfTreat = rt.selfTreatment
    if type(selfTreat) == "table"
        and (selfTreat.phase == "bandaging" or selfTreat.phase == "ai_ripping")
    then
        return true
    end
    if not rt.lootContainerOrder then
        if rt.recentThreat ~= nil or rt.threatGuard ~= nil then
            return true
        end
        local orderKind = record.orderSpec and tostring(record.orderSpec.kind or "") or ""
        local roamMode = record.orderSpec and tostring(record.orderSpec.roamMode or "") or ""
        if orderKind == "travel" or record.travel ~= nil or roamMode == "shelter" then
            return true
        end
        if isCampedOutsideAnchoredBuilding(record) then
            return true
        end
    end
    return false
end

local function exceedsLeaderLeash(record, opts)
    local leader = opts and opts.leader or nil
    local maxLeash = tonumber(opts and opts.maxLeashDist) or 10
    if not leader then return false end
    local lx, ly = tonumber(leader.x), tonumber(leader.y)
    if not lx or not ly then return false end
    local dx = (tonumber(record.x) or 0) - lx
    local dy = (tonumber(record.y) or 0) - ly
    return (dx * dx + dy * dy) > (maxLeash * maxLeash)
end

-- Executes one bounded opportunistic loot step for `record`.
-- Returns (active, status, payload).
function BehaviorLoot.Tick(record, nowMs, opts)
    if type(record) ~= "table" or record.alive == false then
        return false, "dead"
    end
    opts = type(opts) == "table" and opts or {}
    nowMs = tonumber(nowMs) or (PNC.Core and PNC.Core.Now and PNC.Core.Now()) or 0

    if isBlockedByHigherPriority(record) then
        clearTarget(record)
        clearContainerOrder(record)
        return false, "yielded"
    end

    record.runtime = type(record.runtime) == "table" and record.runtime or {}
    local containerOrder = record.runtime.lootContainerOrder
    if type(containerOrder) == "table" and containerOrder.expiresAt
        and nowMs > tonumber(containerOrder.expiresAt)
    then
        clearContainerOrder(record)
        containerOrder = nil
    end

    if not containerOrder and exceedsLeaderLeash(record, opts) then
        clearTarget(record)
        return false, "yielded"
    end

    local policy = opts.policy or WorldLoot.ResolvePolicy(record, opts.ownerPlayer)
    if not containerOrder and (not policy or policy.enabled ~= true) then
        clearTarget(record)
        return false, "disabled"
    end
    if not containerOrder and not record.runtime.lootTarget then
        local packFullUntil = tonumber(record.runtime.scavengePackFullUntil) or 0
        if packFullUntil > 0 and nowMs < packFullUntil then
            return false, "inventory_full_cooldown"
        end
    end
    if not containerOrder and not record.runtime.lootTarget
        and policy and policy.actorKind == "colonist"
        and type(WorldLoot.CanLootAt) == "function"
    then
        local lastCheckAt = tonumber(record.runtime._ownSettlementLootCheckAt) or 0
        local inOwnHome = record.runtime._ownSettlementLootBlocked == true
        if (nowMs - lastCheckAt) >= 2000 or nowMs < lastCheckAt then
            local canLoot, blockReason = WorldLoot.CanLootAt(record, record.x, record.y, record.z, policy)
            inOwnHome = (canLoot == false and blockReason == "own_settlement")
            record.runtime._ownSettlementLootBlocked = inOwnHome
            record.runtime._ownSettlementLootCheckAt = nowMs
        end
        if inOwnHome then
            return false, "own_settlement"
        end
    end

    local target = record.runtime.lootTarget

    if not target then
        local scanned, reason
        if containerOrder and type(WorldLoot.ScanContainerTarget) == "function" then
            local orderPolicy = type(WorldLoot.ResolveEffectiveOrderPolicy) == "function"
                and WorldLoot.ResolveEffectiveOrderPolicy(record, opts.ownerPlayer, policy)
                or (policy or { enabled = true, explicitPlayerOrder = true, categories = {}, preferences = { containers = true } })
            local minWeight
            scanned, reason, minWeight = WorldLoot.ScanContainerTarget(record, containerOrder, nowMs, {
                policy = orderPolicy,
                ownerPlayer = opts.ownerPlayer,
                filter = containerOrder.filter,
                cell = opts.cell,
            })
            if not scanned then
                local collectedCount = tonumber(containerOrder.collectedCount) or 0
                local cLabel = containerOrder.containerName or containerOrder.containerType or "container"
                local oId = containerOrder.orderId
                local prevOrder = containerOrder
                clearContainerOrder(record)
                local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
                if reason == "inventory_full" then
                    delegateOrReportFull(record, prevOrder, minWeight, opts.ownerPlayer, opts.leader, nowMs)
                elseif collectedCount == 0 and reason == "container_empty" then
                    if beats and type(beats.EmitWorldLootContainerEmpty) == "function"
                        and claimOrderDialogue(oId, "empty", nowMs)
                    then
                        pcall(beats.EmitWorldLootContainerEmpty, record, cLabel, opts.ownerPlayer or opts.leader, nowMs)
                    end
                elseif collectedCount == 0 and (reason == "no_usable_items" or reason == "no_matching_items") then
                    if beats and type(beats.EmitWorldLootContainerNoUsable) == "function"
                        and claimOrderDialogue(oId, "no_usable", nowMs)
                    then
                        local summary = formatPolicySummary(orderPolicy)
                        pcall(beats.EmitWorldLootContainerNoUsable, record, cLabel, summary, opts.ownerPlayer or opts.leader, nowMs)
                    end
                end
                return false, reason or "container_done"
            end
            scanned.fromContainerOrder = true
            local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
            if beats and type(beats.EmitWorldLootOrderAck) == "function"
                and claimOrderDialogue(containerOrder.orderId, "ack", nowMs)
            then
                local cLabel = containerOrder.containerName or containerOrder.containerType or "container"
                local summary = formatPolicySummary(orderPolicy)
                pcall(beats.EmitWorldLootOrderAck, record, cLabel, opts.ownerPlayer or opts.leader, nowMs, summary)
            end
        else
            scanned, reason = WorldLoot.ScanNearbyTarget(record, nowMs, {
                policy = policy,
                ownerPlayer = opts.ownerPlayer,
                radius = opts.radius,
                cell = opts.cell,
                cooldownMs = opts.cooldownMs,
                bypassCooldown = opts.bypassCooldown,
                bypassBudget = opts.bypassBudget,
            })
            if not scanned then
                if reason == "inventory_full" then
                    record.runtime.scavengePackFullUntil = nowMs + PACK_FULL_COOLDOWN_MS
                    local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
                    if beats and type(beats.EmitWorldLootPackFull) == "function" then
                        pcall(beats.EmitWorldLootPackFull, record, opts.ownerPlayer or opts.leader, nowMs)
                    end
                end
                return false, reason or "no_target"
            end
        end
        scanned.startedAt = nowMs
        record.runtime.lootTarget = scanned
        target = scanned
    end

    -- Timeout guard so an unreachable shelf never traps an NPC
    local timeout = tonumber(opts.targetTimeoutMs) or (target.fromContainerOrder and CONTAINER_ORDER_TIMEOUT_MS or DEFAULT_TARGET_TIMEOUT_MS)
    if target.phase ~= "INTERACTING" and (nowMs - (tonumber(target.startedAt) or nowMs)) > timeout then
        clearTarget(record)
        clearContainerOrder(record)
        return false, "timeout"
    end

    local zombie = PNC.Registry and type(PNC.Registry.GetLiveZombie) == "function"
        and PNC.Registry.GetLiveZombie(record.id) or nil
    local rx = (zombie and type(zombie.getX) == "function" and tonumber(zombie:getX())) or tonumber(record.x) or 0
    local ry = (zombie and type(zombie.getY) == "function" and tonumber(zombie:getY())) or tonumber(record.y) or 0
    local tx = (tonumber(target.x) or 0) + 0.5
    local ty = (tonumber(target.y) or 0) + 0.5
    local dx = tx - rx
    local dy = ty - ry

    if target.phase == "INTERACTING" then
        if nowMs < (tonumber(target.interactUntil) or 0) then
            return true, "interacting", target
        end
        local effectivePolicy = target.fromContainerOrder
            and type(WorldLoot.ResolveEffectiveOrderPolicy) == "function"
            and WorldLoot.ResolveEffectiveOrderPolicy(record, opts.ownerPlayer, policy)
            or policy
        local ok, result = WorldLoot.CollectTarget(record, target, nowMs, effectivePolicy)
        record.runtime.lootTarget = nil
        if ok then
            if target.fromContainerOrder and type(record.runtime.lootContainerOrder) == "table" then
                record.runtime.lootContainerOrder.collectedCount = (tonumber(record.runtime.lootContainerOrder.collectedCount) or 0) + 1
            end
            return true, "collected", result
        end
        if result == "inventory_full" then
            local prevOrder = target.fromContainerOrder and record.runtime.lootContainerOrder or nil
            if prevOrder then clearContainerOrder(record) end
            delegateOrReportFull(record, prevOrder, target.weight, opts.ownerPlayer, opts.leader, nowMs)
        end
        return false, result
    end

    if (dx * dx + dy * dy) <= PICKUP_RANGE_SQ then
        local scenes = PNC.AnimationScenes
        if zombie and scenes and type(scenes.Request) == "function" then
            if PNC.BehaviorCommon and type(PNC.BehaviorCommon.HaltMovement) == "function" then
                pcall(PNC.BehaviorCommon.HaltMovement, record, zombie, "world_loot_interact")
            end
            if type(zombie.faceLocation) == "function" then
                pcall(zombie.faceLocation, zombie, tx, ty)
            end
            local sceneId = sceneForTarget(target)
            pcall(scenes.Request, record, zombie, sceneId, {
                reason = "world_loot_pickup",
                now = nowMs,
            })
            target.phase = "INTERACTING"
            target.interactScene = sceneId
            target.interactUntil = nowMs + LOOT_ANIM_DURATION_MS
            record.activeBehavior = "ScavengeItem"
            return true, "interacting", target
        end
        local effectivePolicy = target.fromContainerOrder
            and type(WorldLoot.ResolveEffectiveOrderPolicy) == "function"
            and WorldLoot.ResolveEffectiveOrderPolicy(record, opts.ownerPlayer, policy)
            or policy
        local ok, result = WorldLoot.CollectTarget(record, target, nowMs, effectivePolicy)
        record.runtime.lootTarget = nil
        if ok then
            if target.fromContainerOrder and type(record.runtime.lootContainerOrder) == "table" then
                record.runtime.lootContainerOrder.collectedCount = (tonumber(record.runtime.lootContainerOrder.collectedCount) or 0) + 1
            end
            return true, "collected", result
        end
        if result == "inventory_full" then
            local prevOrder = target.fromContainerOrder and record.runtime.lootContainerOrder or nil
            if prevOrder then clearContainerOrder(record) end
            delegateOrReportFull(record, prevOrder, target.weight, opts.ownerPlayer, opts.leader, nowMs)
        end
        return false, result
    end

    -- Resolve walkable adjacent approach tile for solid containers (e.g. fridge)
    -- so PZ's native pathfinder does not fail with native_path_unreachable.
    local moveX, moveY, moveZ = target.approachX, target.approachY, target.approachZ
    if not moveX or not moveY then
        if type(WorldLoot.ResolveApproachPosition) == "function" then
            moveX, moveY, moveZ = WorldLoot.ResolveApproachPosition(target, rx, ry, { cell = opts.cell })
        end
        moveX = moveX or tx
        moveY = moveY or ty
        moveZ = moveZ or (target.z or 0)
        target.approachX, target.approachY, target.approachZ = moveX, moveY, moveZ
    end

    record.activeBehavior = target.fromContainerOrder and "ScavengeItem:order_move" or "ScavengeItem:move"

    -- Dispatch movement toward walkable loot approach tile
    if type(opts.moveFn) == "function" then
        opts.moveFn(record, target.x, target.y, target.z)
    elseif PNC.BehaviorCommon and type(PNC.BehaviorCommon.MoveRecord) == "function" then
        pcall(
            PNC.BehaviorCommon.MoveRecord,
            record,
            zombie,
            moveX,
            moveY,
            moveZ,
            "walk",
            0.55,
            target.fromContainerOrder and "squad_container_loot" or "opportunistic_loot"
        )
    end
    return true, "moving", target
end

function BehaviorLoot.AssignContainerOrder(record, containerSpec, nowMs)
    if type(record) ~= "table" or type(containerSpec) ~= "table" then return false end
    nowMs = tonumber(nowMs) or (PNC.Core and PNC.Core.Now and PNC.Core.Now()) or 0
    clearTarget(record)
    record.runtime = type(record.runtime) == "table" and record.runtime or {}
    record.runtime.lootContainerOrder = {
        orderId = containerSpec.orderId,
        collectedCount = 0,
        x = math.floor(tonumber(containerSpec.x) or 0),
        y = math.floor(tonumber(containerSpec.y) or 0),
        z = math.floor(tonumber(containerSpec.z) or 0),
        objectIndex = tonumber(containerSpec.objectIndex),
        containerType = containerSpec.containerType and tostring(containerSpec.containerType) or nil,
        containerName = containerSpec.containerName and tostring(containerSpec.containerName) or nil,
        filter = containerSpec.filter,
        requestedBy = containerSpec.requestedBy,
        startedAt = nowMs,
        expiresAt = nowMs + (tonumber(containerSpec.ttlMs) or 30000),
    }
    return true
end

function BehaviorLoot.Cancel(record)
    clearTarget(record)
    clearContainerOrder(record)
end

return BehaviorLoot
