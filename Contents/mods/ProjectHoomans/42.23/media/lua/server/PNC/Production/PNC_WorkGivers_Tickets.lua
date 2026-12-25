if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local Givers = PNC.WorkGivers
local I = Givers.Internal
local PCUtil, WorkPolicy, Definitions = I.PCUtil, I.WorkPolicy, I.Definitions
local nowMs, compareStringsAsc, baseIdForRecord = I.nowMs, I.compareStringsAsc, I.baseIdForRecord

local function claimAvailable(claims, claimKey, npcId)
    if not claimKey or not claims or type(claims.IsClaimed) ~= "function" then
        return true
    end
    return claims.IsClaimed(claimKey, tostring(npcId), nowMs()) ~= true
end

local function isWorkerEligibleForTicket(record, operation, baseId, ticket)
    if not record or record.alive == false then
        return false, "WORKER_DEAD"
    end
    local op = tostring(operation or "")
    local forced = type(ticket) == "table" and ticket.forced == true
    -- Check live WorkFatigueGate dynamically for fatigue-gated operations.
    if Definitions.UsesFatigueGate
        and Definitions.UsesFatigueGate(op)
        and PNC.WorkFatigueGate
        and type(PNC.WorkFatigueGate.Check) == "function"
    then
        local fatigueOK, fatigueReason = PNC.WorkFatigueGate.Check(record)
        if not fatigueOK then
            return false, fatigueReason or "WORKER_FATIGUED"
        end
    end
    local workInternal = PNC.WorkService and PNC.WorkService.Internal or nil
    if workInternal and type(workInternal.workerAvailable) == "function" then
        local aff = type(record.affiliation) == "table" and record.affiliation or nil
        local base = baseId and PNC.SettlementRepository
            and type(PNC.SettlementRepository.State) == "table"
            and PNC.SettlementRepository.State.bases
            and PNC.SettlementRepository.State.bases[tostring(baseId)] or nil
        local probeOrder = {
            operation = op,
            baseId = tostring((type(ticket) == "table" and ticket.baseId)
                or baseId or ""),
            colonyId = tostring((type(ticket) == "table" and ticket.colonyId)
                or (base and base.colonyId) or ""),
            factionId = tostring((type(ticket) == "table" and ticket.factionId)
                or (base and base.factionId) or ""),
            manual = forced,
            locationPolicy = Definitions.LocationPolicy
                and Definitions.LocationPolicy(op) or nil,
        }
        -- Preserve empty ownership filters when settlement metadata is absent
        -- (isolated unit tests without full base affiliation fields).
        if not aff then
            probeOrder.colonyId = ""
            probeOrder.factionId = ""
        end
        local available, reason = workInternal.workerAvailable(record, probeOrder)
        if not available then
            return false, reason or "WORKER_UNAVAILABLE"
        end
        return true
    end
    -- Fallback safety guards when WorkService.Internal is not loaded.
    if PNC.HomeDutyService then
        if type(PNC.HomeDutyService.IsCamped) == "function"
            and PNC.HomeDutyService.IsCamped(record) == true
        then
            return false, "WORKER_CAMPED"
        end
        if not forced and type(PNC.HomeDutyService.IsFollowing) == "function"
            and PNC.HomeDutyService.IsFollowing(record) == true
        then
            return false, "FOLLOWING_ACTIVE"
        end
        if type(PNC.HomeDutyService.IsReturningHome) == "function"
            and PNC.HomeDutyService.IsReturningHome(record, baseId) == true
        then
            return false, "WORKER_RETURNING_HOME"
        end
    end
    local spec = record.orderSpec
    if type(spec) == "table" then
        local kind = tostring(spec.kind or "")
        if kind == "camp" then return false, "WORKER_CAMPED" end
        if not forced and kind == tostring(
            PNC.Const and PNC.Const.ORDER_FOLLOW or "follow")
        then
            return false, "FOLLOWING_ACTIVE"
        end
    end
    return true
end

function Givers.ValidateTicket(intent)
    if type(intent) ~= "table" or intent.pullTicket ~= true then return false end
    local record = PNC.Registry and type(PNC.Registry.Get) == "function"
        and PNC.Registry.Get(intent.npcId) or nil
    local baseId = baseIdForRecord(record)
    local eligible, eligibleReason = isWorkerEligibleForTicket(
        record, intent.kind, baseId, intent.ticketData)
    if not eligible then
        return false, eligibleReason
    end
    local claims = PNC.Tasking and PNC.Tasking.Claims or nil
    if intent.claimKey and not claimAvailable(claims, intent.claimKey, intent.npcId) then
        return false, "RESOURCE_CLAIMED"
    end
    local giver = Givers.Get(intent.giverId)
    if giver and type(giver.ValidateTicket) == "function" then
        return giver.ValidateTicket(intent)
    end
    return true
end

local function materializeRuntimeOrderForTicket(intent, assignment)
    local repo = PNC.WorkRepository
    if not repo or type(repo.Put) ~= "function" then return nil end
    local statusDef = Definitions.STATUS or {}
    local ticket = type(intent.ticketData) == "table" and intent.ticketData or {}
    local npcId = tostring(intent.npcId)
    local record = PNC.Registry and type(PNC.Registry.Get) == "function"
        and PNC.Registry.Get(npcId) or nil
    local baseId = baseIdForRecord(record)
    local aff = record and type(record.affiliation) == "table"
        and record.affiliation or nil
    local orderId = tostring(assignment.orderId or assignment.sourceRef
        or intent.sourceRef or intent.taskId)
    local existing = type(repo.Get) == "function" and repo.Get(orderId) or nil
    if existing and existing.transientPullTicket ~= true then
        orderId = "ticket_order:" .. orderId .. ":" .. npcId
    end
    local operation = tostring(intent.kind or ticket.operation or "WORK")
    local now = nowMs()
    local priority = tonumber(ticket.priority)
        or math.floor(((tonumber(intent.urgency) or 0.7) * 200) - 100)
    local isLiveWorker = PNC.Registry
        and type(PNC.Registry.GetLiveZombie) == "function"
        and PNC.Registry.GetLiveZombie(npcId) ~= nil
    local order = {
        id = orderId,
        transientPullTicket = true,
        operation = operation,
        status = statusDef.CLAIMED or "CLAIMED",
        workerId = npcId,
        requiredWorkerId = npcId,
        colonyId = tostring(ticket.colonyId or (aff and aff.communityID) or ""),
        factionId = tostring(ticket.factionId or (aff and aff.factionID) or ""),
        baseId = tostring(ticket.baseId or baseId or ""),
        priority = priority,
        requiredWork = math.max(1, tonumber(ticket.requiredWork) or 1),
        progress = 0,
        executionMode = tostring(ticket.executionMode
            or (isLiveWorker and "LIVE" or "ABSTRACT")),
        phase = ticket.phase or (operation == "CORPSE_HAUL" and "SOURCE_APPROACH" or nil),
        createdAt = tonumber(intent.createdAt) or now,
        updatedAt = now,
        lastProgressAt = now,
        revision = 1,
        claimKey = intent.claimKey,
        giverId = intent.giverId,
        targetKey = intent.targetKey,
        zoneId = intent.zoneId,
        payload = {
            pullTicket = true,
            giverId = intent.giverId,
            claimKey = intent.claimKey,
            zoneId = intent.zoneId,
            targetKey = intent.targetKey,
            x = ticket.x,
            y = ticket.y,
            z = ticket.z,
            sourceX = ticket.sourceX or ticket.x,
            sourceY = ticket.sourceY or ticket.y,
            sourceZ = ticket.sourceZ or ticket.z,
            interactionX = ticket.interactionX or ticket.x,
            interactionY = ticket.interactionY or ticket.y,
            interactionZ = ticket.interactionZ or ticket.z,
            action = ticket.action,
            haulToken = ticket.haulToken,
            deathMarkerId = ticket.deathMarkerId,
        },
    }
    repo.Put(order)
    if record then
        record.runtime = record.runtime or {}
        record.runtime.workOrderId = order.id
    end
    return order
end

local function removeTransientOrder(orderId, npcId)
    local repo = PNC.WorkRepository
    if not orderId or not repo or type(repo.Get) ~= "function" then
        return false
    end
    local order = repo.Get(orderId)
    if not order or order.transientPullTicket ~= true then
        return false
    end
    local workerId = tostring(npcId or order.workerId or "")
    if workerId ~= "" and PNC.Registry and type(PNC.Registry.Get) == "function" then
        local record = PNC.Registry.Get(workerId)
        if record and record.runtime
            and tostring(record.runtime.workOrderId or "") == tostring(orderId)
        then
            record.runtime.workOrderId = nil
        end
    end
    if type(repo.Remove) == "function" then
        return repo.Remove(orderId) == true
    end
    return false
end

function Givers.ClaimTicket(intent)
    if type(intent) ~= "table" or intent.pullTicket ~= true then
        return nil, "NOT_A_PULL_TICKET"
    end
    local claims = PNC.Tasking and PNC.Tasking.Claims or nil
    local claimKey = intent.claimKey
    if claimKey and claims and type(claims.Acquire) == "function" then
        local acquired, reason = claims.Acquire(claimKey, tostring(intent.npcId), {
            domain = "work",
            at = nowMs(),
            ttlMs = 30000,
        })
        if not acquired then
            return nil, reason or "RESOURCE_CLAIMED"
        end
    end
    local giver = Givers.Get(intent.giverId)
    local assignment = {
        claimKey = claimKey,
        claimKeys = claimKey and { claimKey } or nil,
        claimOwnerId = tostring(intent.npcId),
        giverId = intent.giverId,
        targetKey = intent.targetKey,
        zoneId = intent.zoneId,
        pullTicket = true,
    }
    local assignFn = giver and type(giver.AssignTicket) == "function"
        and giver.AssignTicket or nil
    if not assignFn and tostring(intent.kind or "") == "CORPSE_HAUL"
        and PNC.CorpseHaulService and PNC.CorpseHaulService.Internal
        and type(PNC.CorpseHaulService.Internal.assignPullTicket) == "function"
    then
        assignFn = PNC.CorpseHaulService.Internal.assignPullTicket
    end
    if assignFn then
        local extra, err = assignFn(intent, assignment)
        if extra == false or extra == nil then
            if claimKey and claims and type(claims.Release) == "function" then
                claims.Release(claimKey, tostring(intent.npcId), "ticket_assign_failed")
            end
            return nil, err or "TICKET_ASSIGN_FAILED"
        end
        if type(extra) == "table" then
            for k, v in pairs(extra) do assignment[k] = v end
        end
    end
    if not assignment.orderId then
        local order = materializeRuntimeOrderForTicket(intent, assignment)
        if order then
            assignment.orderId = order.id
            assignment.sourceRef = order.id
            assignment.transientOrderId = order.id
            assignment.executionMode = order.executionMode
        end
    elseif not assignment.sourceRef then
        assignment.sourceRef = assignment.orderId
    end
    return assignment
end

function Givers.ReleaseTicket(intentOrLease, reason, assignment)
    if type(intentOrLease) ~= "table" then return true end
    local claims = PNC.Tasking and PNC.Tasking.Claims or nil
    local npcId = tostring(intentOrLease.npcId or "")
    local claimKey = intentOrLease.claimKey
        or (type(assignment) == "table" and assignment.claimKey) or nil
    if not claimKey and type(intentOrLease.claimKeys) == "table" then
        claimKey = intentOrLease.claimKeys[1]
    end
    if claimKey and claims and type(claims.Release) == "function" then
        claims.Release(claimKey, npcId, reason or "ticket_released")
    end
    local transientOrderId = intentOrLease.transientOrderId
        or (type(assignment) == "table" and (assignment.transientOrderId
            or assignment.orderId))
        or intentOrLease.sourceRef
    if transientOrderId then
        local removed = removeTransientOrder(transientOrderId, npcId)
        if not removed and type(assignment) == "table"
            and assignment.durableOrder == true
            and PNC.WorkService and PNC.WorkService.Commands
            and type(PNC.WorkService.Commands.ReleaseWorker) == "function"
            and npcId ~= ""
        then
            PNC.WorkService.Commands.ReleaseWorker(npcId,
                reason or "ticket_released")
        end
    end
    local giverId = intentOrLease.giverId
        or (type(assignment) == "table" and assignment.giverId) or nil
    local giver = Givers.Get(giverId)
    if giver and type(giver.ReleaseTicket) == "function" then
        giver.ReleaseTicket(intentOrLease, reason)
    end
    return true
end

-- ---------------------------------------------------------------------------
-- Built-in WorkGivers: OrderQueue, CorpseHaul, Farming, Lumber, Fishing
-- ---------------------------------------------------------------------------
local function collectAssignableOrders(npcId, assignableFn)
    local Work = PNC.WorkService
    if not Work or not Work.Queries then return {} end
    local indexed = type(Work.Queries.ListAssignableForWorker) == "function"
    local orders = indexed
        and Work.Queries.ListAssignableForWorker(npcId, 64)
        or (type(Work.Queries.List) == "function" and Work.Queries.List() or {})
    local out = {}
    for i = 1, #orders do
        local order = orders[i]
        local ok = (not assignableFn or assignableFn(order))
            and (indexed or not Work.Queries.CanAssign
                or Work.Queries.CanAssign(order.id, npcId) == true)
        if ok then
            out[#out + 1] = order
        end
    end
    return out
end

local function corpseAlreadyOrdered(corpse)
    if type(corpse) ~= "table" then return false end
    local token = corpse.haulToken and tostring(corpse.haulToken) or ""
    local ch = PNC.CorpseHaulService
    if token ~= "" and ch then
        if ch.Runtime and ch.Runtime.byToken and ch.Runtime.byToken[token] then
            return true
        end
        if ch.Internal and type(ch.Internal.workOrderForToken) == "function"
            and ch.Internal.workOrderForToken(token) ~= nil
        then
            return true
        end
    end
    local repo = PNC.WorkRepository
    local byId = repo and repo.State and repo.State.byId or nil
    if type(byId) ~= "table" then return false end
    local statusDef = Definitions.STATUS or {}
    local cx = tonumber(corpse.x)
    local cy = tonumber(corpse.y)
    local cz = tonumber(corpse.z or 0)
    for _, order in pairs(byId) do
        if type(order) == "table" and order.operation == "CORPSE_HAUL"
            and order.status ~= (statusDef.CANCELLED or "CANCELLED")
            and order.status ~= (statusDef.COMPLETED or "COMPLETED")
            and order.status ~= (statusDef.FAILED or "FAILED")
        then
            local p = order.payload
            if type(p) == "table" then
                if token ~= "" and tostring(p.haulToken or "") == token then
                    return true
                end
                if cx ~= nil and cy ~= nil
                    and tonumber(p.sourceX) == cx
                    and tonumber(p.sourceY) == cy
                    and tonumber(p.sourceZ or 0) == cz
                then
                    return true
                end
            end
        end
    end
    return false
end

local function makeZonePullGiver(id, job, operation, claimPrefix)
    return {
        id = id,
        job = job,
        operation = operation,
        HasWork = function(baseId)
            local bb = PNC.WorkBlackboard
            if bb then
                if operation == "CORPSE_HAUL" then
                    if #(bb.GetKnownCorpses(baseId) or {}) > 0 then return true end
                end
                if #(bb.GetTargets(baseId, operation) or {}) > 0 then
                    return true
                end
            end
            local wz = PNC.WorkZoneService
            if wz and type(wz.ListZones) == "function" then
                local zones = wz.ListZones({ operation = operation, enabled = true })
                for i = 1, #zones do
                    local z = zones[i]
                    if z and (z.baseId == "" or z.baseId == baseId
                        or z.colonyId == baseId)
                    then
                        return true
                    end
                end
            end
            return false
        end,
        PullTicket = function(baseId, record, claims)
            local bb = PNC.WorkBlackboard
            if operation == "CORPSE_HAUL" and bb then
                local corpses = bb.GetKnownCorpses(baseId)
                for i = 1, #corpses do
                    local c = corpses[i]
                    local claimKey = claimPrefix .. ":" .. tostring(c.key)
                    local tokenClaim = c.haulToken
                        and (claimPrefix .. ":" .. tostring(c.haulToken)) or nil
                    if not corpseAlreadyOrdered(c)
                        and claimAvailable(claims, claimKey, record.id)
                        and (not tokenClaim
                            or claimAvailable(claims, tokenClaim, record.id))
                    then
                        return {
                            id = c.key,
                            targetKey = c.key,
                            operation = operation,
                            claimKey = claimKey,
                            priority = 10,
                            baseId = baseId,
                            x = c.x, y = c.y, z = c.z,
                            haulToken = c.haulToken,
                            deathMarkerId = c.deathMarkerId,
                            isPlayer = c.isPlayer,
                            createdAt = c.observedAt or nowMs(),
                        }
                    end
                end
            end
            if bb then
                local targets = bb.GetTargets(baseId, operation)
                for i = 1, #targets do
                    local t = targets[i]
                    local claimKey = claimPrefix .. ":" .. tostring(t.key)
                    if claimAvailable(claims, claimKey, record.id) then
                        return {
                            id = t.key,
                            targetKey = t.key,
                            zoneId = t.zoneId,
                            operation = operation,
                            claimKey = claimKey,
                            priority = tonumber(t.priority) or 40,
                            baseId = baseId,
                            x = t.x, y = t.y, z = t.z,
                            action = t.action,
                            createdAt = t.createdAt or nowMs(),
                        }
                    end
                end
            end
            return nil
        end,
    }
end


I.collectAssignableOrders = collectAssignableOrders
I.makeZonePullGiver = makeZonePullGiver
I.isWorkerEligibleForTicket = isWorkerEligibleForTicket
