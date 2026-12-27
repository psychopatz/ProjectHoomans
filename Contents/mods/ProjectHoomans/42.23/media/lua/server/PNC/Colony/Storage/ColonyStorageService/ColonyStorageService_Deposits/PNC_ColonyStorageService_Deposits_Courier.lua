if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Service = PNC.ColonyStorageService
local Internal = Service.Internal

local function updateCourier(record, state, reason, details)
    record.runtime = record.runtime or {}
    local job = record.runtime.storageCourier or {}
    job.state = tostring(state or "FAILED")
    job.reason = reason and tostring(reason) or nil
    job.updatedAt = PNC.Core.Now()
    job.revision = math.max(0, math.floor(tonumber(job.revision) or 0)) + 1
    if details then
        job.itemCount = tonumber(details.itemCount) or job.itemCount
        job.quantity = tonumber(details.quantity) or job.quantity
        if details.skippedCount ~= nil then
            job.skippedCount = tonumber(details.skippedCount) or 0
        end
    end
    record.runtime.storageCourier = job
    if PNC.Registry and PNC.Registry.MarkDirty then
        PNC.Registry.MarkDirty(record, "storage_courier_" .. string.lower(job.state))
    end
    return job
end

local function notifyCourierOwner(record)
    local job = record.runtime and record.runtime.storageCourier or nil
    local owner = job and PNC.Core.ResolvePlayerByUsername
        and PNC.Core.ResolvePlayerByUsername(job.requestedBy) or nil
    if owner and PNC.Network and PNC.Network.SendCharacterPayload then
        PNC.Network.SendCharacterPayload(owner, record)
    end
    if PNC.Network and PNC.Network.BroadcastRecord then
        PNC.Network.BroadcastRecord(record, "storage_courier")
    end
end

function Service.CompleteNPCCourier(record, options)
    options = type(options) == "table" and options or {}
    local job = record and record.runtime and record.runtime.storageCourier or nil
    if not job or job.state ~= "RETURNING_HOME" then
        return false, "courier_not_pending"
    end
    if record.alive == false then
        updateCourier(record, "FAILED", "npc_not_available")
        notifyCourierOwner(record)
        return false, "npc_not_available"
    end
    local atHome = PNC.HomeDutyService.IsAtHome(record, job.baseId)
    if not atHome and options.arrivedAtHome == true then
        local pt = options.homePoint
        if type(pt) == "table" and tonumber(pt.x) and tonumber(pt.y) then
            local dx = (tonumber(record.x) or 0) - tonumber(pt.x)
            local dy = (tonumber(record.y) or 0) - tonumber(pt.y)
            local tol = math.max(3, (tonumber(pt.radius) or 3) + 2)
            if (dx * dx + dy * dy) <= (tol * tol) then
                atHome = true
            end
        else
            atHome = true
        end
    end
    if not atHome then
        return false, "courier_not_home"
    end
    local storage = Internal.Repository.Get(job.storageId)
    if not storage then
        updateCourier(record, "FAILED", "storage_not_found")
        notifyCourierOwner(record)
        return false, "storage_not_found"
    end
    updateCourier(record, "DEPOSITING")
    local _, _, preflight = Internal.Preflight(storage, {})
    local availableWeight = preflight and tonumber(preflight.availableWeight) or nil
    local source, reason, items, quantity, skippedCount =
        Internal.NPCBulkSource(record, {
            maxWeight = availableWeight,
            keepSurvivalReserve = job.keepSurvivalReserve == true,
        })
    if not source then
        local state = reason == "no_depositable_items" and "COMPLETED" or "FAILED"
        updateCourier(record, state, reason, {
            itemCount = 0, quantity = 0, skippedCount = skippedCount or 0,
        })
        notifyCourierOwner(record)
        return state == "COMPLETED", reason
    end
    local ok, details
    ok, reason, details = Internal.TransferIntoStorage(storage, source, quantity)
    if ok then
        local activity = {}
        for index = 1, #items do
            activity[#activity + 1] = {
                fullType = items[index].type,
                quantity = math.max(1,
                    math.floor(tonumber(items[index].stack) or 1)),
            }
        end
        Internal.RecordActivity(storage, "STORE",
            tostring(record.name or record.id), activity, "npc_courier")
        local completionReason = (tonumber(skippedCount) or 0) > 0
            and "deposited_partial" or "deposited"
        if type(details) == "table" then
            details.skippedCount = tonumber(skippedCount) or 0
        end
        updateCourier(record, "COMPLETED", completionReason, {
            itemCount = #items,
            quantity = quantity,
            skippedCount = tonumber(skippedCount) or 0,
        })
        local returnedToPlayer = false
        if job.returnAfterDeposit == true
            and PNC.HomeDutyService
            and type(PNC.HomeDutyService.SendToPlayer) == "function"
        then
            local owner = PNC.Core and PNC.Core.ResolvePlayerByUsername
                and PNC.Core.ResolvePlayerByUsername(job.requestedBy) or nil
            if owner then
                local sentBack = PNC.HomeDutyService.SendToPlayer(
                    record, owner, "courier_return_to_player")
                returnedToPlayer = sentBack == true
            end
        end
        if PNC.AbstractAftermathService
            and type(PNC.AbstractAftermathService.BroadcastOutcome) == "function"
        then
            local npcName = tostring(record.name or record.id or "Courier")
            local skipped = tonumber(skippedCount) or 0
            local msg
            if skipped > 0 then
                msg = string.format(
                    "%s dropped off %d item(s) at base storage (%d left - storage full).",
                    npcName, tonumber(quantity) or 0, skipped)
            elseif returnedToPlayer then
                msg = string.format(
                    "%s dropped off %d item(s) at base storage and is heading back to you.",
                    npcName, tonumber(quantity) or 0)
            else
                msg = string.format(
                    "%s dropped off %d item(s) at base storage.",
                    npcName, tonumber(quantity) or 0)
            end
            pcall(PNC.AbstractAftermathService.BroadcastOutcome, {
                kind = "COURIER_DEPOSIT_COMPLETE",
                x = tonumber(record.x) or 0,
                y = tonumber(record.y) or 0,
                text = msg,
            })
        end
        -- Ring the owner's radio if the courier carries a walkie-talkie
        local gear = PNC.Equipment and PNC.Equipment.RadioGear or nil
        local hasRadio = gear and type(gear.HasEquipped) == "function" and gear.HasEquipped(record) == true
        local incoming = PsychopatzCore and PsychopatzCore.RadioIncomingCall or nil
        if not incoming then
            local okInc, loadedInc = pcall(require, "PsychopatzCore/Radio/PsychopatzRadioIncomingCall")
            if okInc and type(loadedInc) == "table" then incoming = loadedInc end
        end
        if hasRadio and incoming and type(incoming.DispatchToPlayer) == "function" then
            local ownerKey = job.requestedBy or "player:local"
            pcall(incoming.DispatchToPlayer, ownerKey, {
                callType = "pnc.courier_completed",
                dedupeKey = "pnc:courier_done:" .. tostring(record.id) .. ":" .. tostring(job.revision or 0),
                actorID = tostring(record.id),
                targetID = tostring(record.id),
                callerLabel = tostring(record.name or record.id or "Courier"),
                subtitle = returnedToPlayer and "DROPPED OFF - RETURNING" or "STORAGE DROP-OFF DONE",
                callerPos = { x = tonumber(record.x) or 0, y = tonumber(record.y) or 0, z = tonumber(record.z) or 0 },
                meta = {
                    quantity = tonumber(quantity) or 0,
                    skippedCount = tonumber(skippedCount) or 0,
                    returnedToPlayer = returnedToPlayer == true,
                },
            })
        end
    else
        Service.Metrics.transferFailures = Service.Metrics.transferFailures + 1
        updateCourier(record, "FAILED", reason)
    end
    notifyCourierOwner(record)
    return ok, reason, details, storage, record
end

function Service.RequestNPCCourierDeposit(player, args, homeOptions)
    args = type(args) == "table" and args or {}
    if not Internal.RememberRequest(player, args.requestId) then
        return false, "duplicate_request"
    end
    local storage, reason = Service.ResolveForPlayer(player, args.storageId)
    if not storage then return false, reason end
    local access = Service.BuildPlayerAccess(player, storage)
    if access.hasStockpile ~= true then
        return false, "stockpile_required", nil, storage
    end
    local record = args.npcId and PNC.Registry.Get(tostring(args.npcId)) or nil
    if not record or record.alive == false then
        return false, "npc_not_found", nil, storage, record
    end
    local ownsNPC = PNC.CompanionCommands
        and PNC.CompanionCommands.IsOwnedByPlayer
        and PNC.CompanionCommands.IsOwnedByPlayer(record, player) == true
    if not ownsNPC and not Internal.DebugAllowed(player) then
        return false, "npc_not_owned", nil, storage, record
    end
    local keepSurvivalReserve = args.keepSurvivalReserve == true
        or (type(homeOptions) == "table" and homeOptions.keepSurvivalReserve == true)
    local source, emptyReason = Internal.NPCBulkSource(record, {
        keepSurvivalReserve = keepSurvivalReserve,
    })
    if not source then
        return false, emptyReason, nil, storage, record
    end
    local returnAfterDeposit = args.returnAfterDeposit == true
        or (type(homeOptions) == "table" and homeOptions.returnAfterDeposit == true)
    record.runtime = record.runtime or {}
    record.runtime.storageCourier = {
        id = PNC.Core.GenerateID("storage_courier"),
        state = "RETURNING_HOME",
        storageId = storage.id,
        baseId = access.baseId,
        returnAfterDeposit = returnAfterDeposit,
        keepSurvivalReserve = keepSurvivalReserve,
        requestedBy = player and player.getUsername
            and tostring(player:getUsername() or "") or "",
        requestedAt = PNC.Core.Now(),
        updatedAt = PNC.Core.Now(),
        revision = 1,
    }
    local dispatchOptions = {}
    if type(homeOptions) == "table" then
        for k, v in pairs(homeOptions) do dispatchOptions[k] = v end
    end
    if dispatchOptions.allowFollowOverride == nil then
        dispatchOptions.allowFollowOverride = true
    end
    dispatchOptions.cancelReason = dispatchOptions.cancelReason
        or "storage_courier_requested"
    if PNC.HomeDutyService.IsAtHome(record, access.baseId) then
        local ok, why, details = Service.CompleteNPCCourier(record)
        return ok, why, details, storage, record
    end
    local sent, sendReason, journey
    if PNC.HomeDutyService.DispatchReturnHome then
        sent, sendReason, journey = PNC.HomeDutyService.DispatchReturnHome(
            record, access.baseId, "storage_courier", dispatchOptions)
    else
        if PNC.WorkService and PNC.WorkService.Commands
            and PNC.WorkService.Commands.ReleaseWorker
            and record.runtime.workOrderId
        then
            PNC.WorkService.Commands.ReleaseWorker(record.id,
                "storage_courier_requested")
        end
        sent, sendReason, journey = PNC.HomeDutyService.SendHome(
            record, access.baseId, "storage_courier", dispatchOptions)
    end
    if not sent then
        updateCourier(record, "FAILED", sendReason)
        return false, sendReason, nil, storage, record
    end
    updateCourier(record, "RETURNING_HOME", sendReason)
    return true, "courier_returning_home", {
        courier = PNC.Core.DeepCopy(record.runtime.storageCourier),
        journeyId = journey and journey.journeyId or nil,
    }, storage, record
end

return Service
