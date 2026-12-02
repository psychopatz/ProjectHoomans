-- Pull-based WorkGiver registry for UnifiedWorkSystemV2.
-- Evaluates FORCED_ORDER first, then enabled colony jobs in strict
-- P1 -> P2 -> P3 -> P4 order with early short-circuit on the first valid tier,
-- coordinating multi-worker contention atomically through PNC.Tasking.Claims.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.WorkGivers = PNC.WorkGivers or {}

local Givers = PNC.WorkGivers
local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local WorkPolicy = PNC.WorkPolicy
    or require "PNC/Core/Production/WorkDefinition/PNC_WorkPolicy"
local Definitions = PNC.WorkDefinitions
    or require "PNC/Core/Production/WorkDefinition/PNC_WorkDefinitions"

Givers.ById = Givers.ById or {}
Givers.Order = Givers.Order or {}
Givers.ByJob = Givers.ByJob or {}

local function nowMs()
    return PNC.Core and type(PNC.Core.Now) == "function" and PNC.Core.Now() or 0
end

local function compareStringsAsc(a, b)
    return tostring(a) < tostring(b)
end

local function baseIdForRecord(record)
    if not record then return nil end
    if record.homeBaseId and tostring(record.homeBaseId) ~= "" then
        return tostring(record.homeBaseId)
    end
    if PNC.HomeDutyService and type(PNC.HomeDutyService.GetBaseId) == "function" then
        local id = PNC.HomeDutyService.GetBaseId(record)
        if id and tostring(id) ~= "" then return tostring(id) end
    end
    local aff = record.affiliation
    if type(aff) == "table" then
        if aff.baseId and tostring(aff.baseId) ~= "" then
            return tostring(aff.baseId)
        end
        if aff.communityID and tostring(aff.communityID) ~= "" then
            return tostring(aff.communityID)
        end
    end
    return "default"
end

function Givers.Reset()
    Givers.ById = {}
    Givers.Order = {}
    Givers.ByJob = {}
end

function Givers.Register(spec)
    if type(spec) ~= "table" or tostring(spec.id or "") == "" then
        return false, "INVALID_WORK_GIVER"
    end
    local id = tostring(spec.id)
    local isNew = Givers.ById[id] == nil
    Givers.ById[id] = spec
    if isNew then
        Givers.Order[#Givers.Order + 1] = id
    end
    local jobs = {}
    if type(spec.jobs) == "table" then
        for i = 1, #spec.jobs do jobs[#jobs + 1] = tostring(spec.jobs[i]) end
    elseif spec.job and tostring(spec.job) ~= "" then
        jobs[1] = tostring(spec.job)
    else
        jobs[1] = "*"
    end
    for i = 1, #jobs do
        local job = jobs[i]
        local list = Givers.ByJob[job] or {}
        local exists = false
        for j = 1, #list do
            if list[j] == id then exists = true; break end
        end
        if not exists then list[#list + 1] = id end
        Givers.ByJob[job] = list
    end
    return true
end

function Givers.Get(id)
    return id and Givers.ById[tostring(id)] or nil
end

function Givers.ListForJob(job)
    local out = {}
    local seen = {}
    local specific = Givers.ByJob[tostring(job or "")] or {}
    local wildcard = Givers.ByJob["*"] or {}
    for i = 1, #specific do
        local id = specific[i]
        if Givers.ById[id] and not seen[id] then
            seen[id] = true
            out[#out + 1] = Givers.ById[id]
        end
    end
    for i = 1, #wildcard do
        local id = wildcard[i]
        if Givers.ById[id] and not seen[id] then
            seen[id] = true
            out[#out + 1] = Givers.ById[id]
        end
    end
    return out
end

local function makeCandidateFromOrder(order, record, forced, workPriority)
    local priority = tonumber(order.priority) or 0
    local isForced = forced == true or order.manual == true or priority >= 90
    local job = Definitions.JOB_BY_OPERATION
        and Definitions.JOB_BY_OPERATION[order.operation]
    return {
        taskId = order.id,
        npcId = tostring(record.id),
        kind = order.operation,
        sourceDomain = "work",
        sourceRef = order.id,
        precedence = isForced and "FORCED_ORDER" or "NORMAL_WORK",
        urgency = math.max(0, math.min(1, (priority + 100) / 200)),
        workPriority = workPriority ~= nil and workPriority
            or (job and WorkPolicy.GetPriority(record, job) or nil),
        capability = Definitions.CAPABILITY_BY_OPERATION
            and Definitions.CAPABILITY_BY_OPERATION[order.operation]
            or "work.construction",
        interruptPolicy = "NORMAL",
        revision = order.revision or 1,
        createdAt = order.createdAt or nowMs(),
    }
end

local function makeCandidateFromTicket(giver, ticket, record, workPriority)
    local priority = tonumber(ticket.priority) or 40
    local isForced = ticket.forced == true or priority >= 90
    local operation = tostring(ticket.operation or giver.operation or "WORK")
    local targetKey = tostring(ticket.targetKey or ticket.id or "ticket")
    local taskId = tostring(ticket.taskId
        or ("ticket:" .. tostring(giver.id) .. ":" .. targetKey))
    return {
        taskId = taskId,
        npcId = tostring(record.id),
        kind = operation,
        sourceDomain = "work",
        sourceRef = tostring(ticket.sourceRef or taskId),
        precedence = isForced and "FORCED_ORDER" or "NORMAL_WORK",
        urgency = math.max(0, math.min(1, (priority + 100) / 200)),
        workPriority = workPriority,
        capability = Definitions.CAPABILITY_BY_OPERATION
            and Definitions.CAPABILITY_BY_OPERATION[operation]
            or "work.construction",
        interruptPolicy = "NORMAL",
        revision = tonumber(ticket.revision) or 1,
        createdAt = tonumber(ticket.createdAt) or nowMs(),
        pullTicket = true,
        giverId = tostring(giver.id),
        claimKey = ticket.claimKey,
        zoneId = ticket.zoneId,
        targetKey = targetKey,
        ticketData = ticket,
    }
end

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

function Givers.RegisterDefaults()
    Givers.Register({
        id = "OrderQueue",
        job = "*",
        operation = "ORDER_QUEUE",
        HasWork = function(_, _, ctx)
            return ctx and type(ctx.ordersByJob) == "table"
                and #(ctx.ordersByJob[ctx.currentJob] or {}) > 0
        end,
        PullTicket = function(_, record, _, ctx)
            local list = ctx and ctx.ordersByJob
                and ctx.ordersByJob[ctx.currentJob] or nil
            if not list or #list == 0 then return nil end
            return list
        end,
        isOrderQueue = true,
    })
    Givers.Register(makeZonePullGiver("CorpseHaul", "CorpseHaul",
        "CORPSE_HAUL", "corpse"))
    Givers.Register(makeZonePullGiver("Farming", "Farmer",
        "FARMING", "farm_tile"))
    Givers.Register(makeZonePullGiver("Lumber", "Lumber",
        "LUMBER", "lumber_tree"))
    Givers.Register(makeZonePullGiver("Fishing", "Fishing",
        "FISHING", "fishing_spot"))
end

Givers.RegisterDefaults()

---Evaluates forced orders first, then enabled jobs strictly P1 -> P2 -> P3 -> P4,
---short-circuiting on the highest priority tier that produces valid work.
function Givers.PullBestCandidates(npcId, opts)
    opts = type(opts) == "table" and opts or {}
    local record = PNC.Registry and PNC.Registry.Get
        and PNC.Registry.Get(npcId) or nil
    if not record or record.alive == false then return {} end

    local baseId = opts.baseId or baseIdForRecord(record)
    local claims = PNC.Tasking and PNC.Tasking.Claims or nil
    local shortCircuit = opts.shortCircuit ~= false
    local collectDiag = opts.collectDiagnostics == true
    local diag = collectDiag and {
        baseId = baseId,
        tiersChecked = 0,
        jobsChecked = {},
        skippedDisabledJobs = {},
        noWorkJobs = {},
    } or nil

    local forcedCandidates = {}
    local ordersByJob = {}
    local unmappedOrders = {}
    local assignableOrders = collectAssignableOrders(npcId, opts.assignableFn)
    for i = 1, #assignableOrders do
        local order = assignableOrders[i]
        local priority = tonumber(order.priority) or 0
        local forced = order.manual == true or priority >= 90
        if forced then
            forcedCandidates[#forcedCandidates + 1] =
                makeCandidateFromOrder(order, record, true, nil)
        else
            local job = Definitions.JOB_BY_OPERATION
                and Definitions.JOB_BY_OPERATION[order.operation]
            if job then
                ordersByJob[job] = ordersByJob[job] or {}
                ordersByJob[job][#ordersByJob[job] + 1] = order
            else
                unmappedOrders[#unmappedOrders + 1] = order
            end
        end
    end

    if #forcedCandidates > 0 and shortCircuit then
        return forcedCandidates, diag
    end

    -- Bucket enabled jobs into strict P1..P4 tiers
    local tiers = { {}, {}, {}, {} }
    local jobsList = Definitions.COLONY_JOBS or {}
    for i = 1, #jobsList do
        local job = jobsList[i]
        local prio = WorkPolicy.GetPriority(record, job)
        if prio >= 1 and prio <= 4 then
            tiers[prio][#tiers[prio] + 1] = job
        elseif diag then
            diag.skippedDisabledJobs[#diag.skippedDisabledJobs + 1] = job
        end
    end

    local results = {}
    for i = 1, #forcedCandidates do
        results[#results + 1] = forcedCandidates[i]
    end

    local ctx = { ordersByJob = ordersByJob }
    for tier = 1, 4 do
        local tierJobs = tiers[tier]
        local tierFound = 0
        if diag then diag.tiersChecked = diag.tiersChecked + 1 end
        for jIdx = 1, #tierJobs do
            local job = tierJobs[jIdx]
            ctx.currentJob = job
            if diag then diag.jobsChecked[#diag.jobsChecked + 1] = job end
            local jobGivers = Givers.ListForJob(job)
            local foundForJob = false
            local hasDurableOrder = false
            -- Always evaluate durable OrderQueue orders for this job first so a
            -- validated queued WorkOrder is never outranked by a pull ticket.
            for gIdx = 1, #jobGivers do
                local giver = jobGivers[gIdx]
                if giver.isOrderQueue == true then
                    local jobOrders = ordersByJob[job]
                    if jobOrders and #jobOrders > 0 then
                        for oIdx = 1, #jobOrders do
                            results[#results + 1] = makeCandidateFromOrder(
                                jobOrders[oIdx], record, false, tier)
                            tierFound = tierFound + 1
                            foundForJob = true
                            hasDurableOrder = true
                        end
                    end
                end
            end
            if not hasDurableOrder then
                for gIdx = 1, #jobGivers do
                    local giver = jobGivers[gIdx]
                    if giver.isOrderQueue ~= true
                        and type(giver.HasWork) == "function"
                        and type(giver.PullTicket) == "function"
                        and isWorkerEligibleForTicket(record, giver.operation, baseId)
                        and giver.HasWork(baseId, record, ctx) == true
                    then
                        local ticket = giver.PullTicket(baseId, record, claims, ctx)
                        if type(ticket) == "table" then
                            results[#results + 1] = makeCandidateFromTicket(
                                giver, ticket, record, tier)
                            tierFound = tierFound + 1
                            foundForJob = true
                        end
                    end
                end
            end
            if diag and not foundForJob then
                diag.noWorkJobs[#diag.noWorkJobs + 1] = job
            end
        end
        if tier == WorkPolicy.DEFAULT_PRIORITY and #unmappedOrders > 0 then
            for uIdx = 1, #unmappedOrders do
                results[#results + 1] = makeCandidateFromOrder(
                    unmappedOrders[uIdx], record, false, tier)
                tierFound = tierFound + 1
            end
        end
        if tierFound > 0 and shortCircuit then
            break
        end
    end

    return results, diag
end

return Givers
