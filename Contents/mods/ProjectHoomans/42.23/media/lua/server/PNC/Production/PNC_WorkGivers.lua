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


local I = Givers.Internal or {}
Givers.Internal = I
I.PCUtil = PCUtil
I.WorkPolicy = WorkPolicy
I.Definitions = Definitions
I.nowMs = nowMs
I.compareStringsAsc = compareStringsAsc
I.baseIdForRecord = baseIdForRecord

require "PNC/Production/PNC_WorkGivers_Tickets"

local isWorkerEligibleForTicket = I.isWorkerEligibleForTicket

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
    Givers.Register(I.makeZonePullGiver("CorpseHaul", "CorpseHaul",
        "CORPSE_HAUL", "corpse"))
    Givers.Register(I.makeZonePullGiver("Farming", "Farmer",
        "FARMING", "farm_tile"))
    Givers.Register(I.makeZonePullGiver("Lumber", "Lumber",
        "LUMBER", "lumber_tree"))
    Givers.Register(I.makeZonePullGiver("Fishing", "Fishing",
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
    local assignableOrders = I.collectAssignableOrders(npcId, opts.assignableFn)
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
