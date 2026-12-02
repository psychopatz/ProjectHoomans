-- Corpse haul automatic assignment and queueing.
--
-- This provider selects eligible corpses and creates bounded background
-- orders. Manual requests are loaded by the sibling manual provider.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Service = PNC.CorpseHaulService
local Internal = Service.Internal
local Core = PNC.Core
local Work = PNC.WorkService
local WorkRepository = PNC.WorkRepository

local function findBaseAssignment(base, preferred, claimNpcId)
    local configuration = Internal.configurationFor(base)
    if not configuration or not configuration.sourceRegion then
        return nil, "CORPSE_HAUL_NOT_CONFIGURED"
    end
    local destinationRegion = configuration.destinationRegion
    local facilities = destinationRegion and {} or Internal.stockpileFacilities(base)
    local corpses = Internal.scanBaseCorpses(base)
    local sawReserved = false
    local sawDropFailure = false
    if #corpses <= 0 then
        return nil, "NO_CORPSE_IN_SOURCE_REGION"
    end
    if PNC.WorkBlackboard
        and type(PNC.WorkBlackboard.RecordCorpseObserved) == "function"
    then
        for i = 1, #corpses do
            local observed = corpses[i]
            if observed and observed.x ~= nil and observed.y ~= nil then
                PNC.WorkBlackboard.RecordCorpseObserved(base.id, {
                    key = observed.token or observed.deathMarkerId
                        or (tostring(observed.x) .. ":" .. tostring(observed.y)
                            .. ":" .. tostring(observed.z or 0)),
                    x = observed.x,
                    y = observed.y,
                    z = observed.z or 0,
                    haulToken = observed.token,
                    deathMarkerId = observed.deathMarkerId,
                })
            end
        end
    end
    if not destinationRegion and #facilities <= 0 then
        return nil, "NO_STOCKPILE_DESTINATION"
    end
    -- When fulfilling a specific pull ticket, try the ticket's observed corpse first.
    local orderedCorpses = corpses
    if type(preferred) == "table" and #corpses > 1 then
        local prefToken = preferred.haulToken and tostring(preferred.haulToken) or ""
        local prefX = tonumber(preferred.x)
        local prefY = tonumber(preferred.y)
        local prefZ = tonumber(preferred.z or 0)
        local first, rest = {}, {}
        for i = 1, #corpses do
            local c = corpses[i]
            local tokenMatch = prefToken ~= "" and tostring(c.token or "") == prefToken
            local coordMatch = prefX ~= nil and prefY ~= nil
                and tonumber(c.x) == prefX and tonumber(c.y) == prefY
                and tonumber(c.z or 0) == prefZ
            if tokenMatch or coordMatch then
                first[#first + 1] = c
            else
                rest[#rest + 1] = c
            end
        end
        if #first > 0 then
            orderedCorpses = first
            for i = 1, #rest do orderedCorpses[#orderedCorpses + 1] = rest[i] end
        end
    end
    for _, candidate in ipairs(orderedCorpses) do
        local data = candidate.corpse:getModData()
        local token = candidate.token
        local claims = PNC.Tasking and PNC.Tasking.Claims or nil
        local active = token and (Internal.workOrderForToken(token)
            or Service.Runtime.byToken[token]
            or (claims and type(claims.IsClaimed) == "function"
                and claims.IsClaimed("corpse:" .. tostring(token),
                    claimNpcId and tostring(claimNpcId) or nil))) or nil
        local stale = data and data.PNC_CorpseHaulTaskId
        if not active and (not stale or not Service.IsLifecycleProtected(stale)) then
            if stale then
                data.PNC_CorpseHaulTaskId = nil
                Internal.transmit(candidate.corpse)
                stale = nil
            end
            if not stale then
                local destinations = destinationRegion and { {} } or facilities
                for _, facility in ipairs(destinations) do
                    local facilityId = facility and facility.id or nil
                    local drop = Internal.findDropPoint(facilityId, candidate.x,
                        candidate.y, candidate.z, destinationRegion)
                    if drop then
                        token = Service.GetCorpseToken(candidate.corpse, true)
                        if not token then
                            return nil, "CORPSE_TOKEN_UNAVAILABLE"
                        end
                        return {
                            haulToken = token,
                            deathMarkerId = candidate.deathMarkerId,
                            baseId = base.id, facilityId = facilityId,
                            sourceX = candidate.x, sourceY = candidate.y,
                            sourceZ = candidate.z,
                            interactionX = candidate.x,
                            interactionY = candidate.y,
                            interactionZ = candidate.z,
                            dropX = drop.x, dropY = drop.y, dropZ = drop.z,
                            destinationRegion = destinationRegion
                                and (Core.DeepCopy
                                    and Core.DeepCopy(destinationRegion)
                                    or destinationRegion) or nil,
                        }
                    end
                    sawDropFailure = true
                end
            end
        else
            sawReserved = true
        end
        if not token and data and data.PNC_CorpseHaulTaskId then
            sawReserved = true
        end
    end
    if sawDropFailure then return nil, "NO_DROP_POINT" end
    if sawReserved then return nil, "CORPSE_ALREADY_RESERVED" end
    return nil, "NO_DROP_POINT"
end


local function queuePendingOrders()
    local settlements = PNC.SettlementRepository
    local queued = 0
    if not Work or not Work.Commands or not Work.Commands.Queue
        or not settlements or not settlements.Load
    then return queued end
    settlements.Load()
    for _, base in pairs(settlements.State and settlements.State.bases or {}) do
        if Internal.pendingCorpseOrderCount(base.id)
            < Service.MAX_PENDING_CORPSE_ORDERS_PER_BASE
        then
            local assignment = findBaseAssignment(base)
            if assignment then
                local configuration = Internal.configurationFor(base)
                local order = Work.Commands.Queue({
                    operation = "CORPSE_HAUL", colonyId = base.colonyId,
                    factionId = base.factionId, baseId = base.id,
                    quantity = 1, requiredWork = 1, priority = 10,
                    locationPolicy = { start = "HOME", execution = "REMOTE",
                        returnHome = "HOME" },
                    phase = "SOURCE_APPROACH",
                    payload = {
                        haulToken = assignment.haulToken,
                        deathMarkerId = assignment.deathMarkerId,
                        sourceX = assignment.sourceX,
                        sourceY = assignment.sourceY,
                        sourceZ = assignment.sourceZ,
                        interactionX = assignment.interactionX,
                        interactionY = assignment.interactionY,
                        interactionZ = assignment.interactionZ,
                        dropX = assignment.dropX, dropY = assignment.dropY,
                        dropZ = assignment.dropZ,
                        facilityId = assignment.facilityId,
                        destinationRegion = assignment.destinationRegion,
                        configurationRevision = configuration
                            and configuration.revision or 0,
                    },
                })
                if order then
                    queued = queued + 1
                    if Internal.invalidateBaseScanCache then
                        Internal.invalidateBaseScanCache(base.id)
                    end
                end
            end
        end
    end
    return queued
end

local function resolveBaseForTicket(intent)
    local settlements = PNC.SettlementRepository
    if not settlements then return nil end
    if type(settlements.Load) == "function" then settlements.Load() end
    local bases = settlements.State and settlements.State.bases or nil
    if type(bases) ~= "table" then return nil end
    local ticket = type(intent.ticketData) == "table" and intent.ticketData or {}
    local record = PNC.Registry and type(PNC.Registry.Get) == "function"
        and PNC.Registry.Get(intent.npcId) or nil
    local baseId = (ticket.baseId and tostring(ticket.baseId) ~= "" and tostring(ticket.baseId))
        or (record and record.homeBaseId and tostring(record.homeBaseId) ~= ""
            and tostring(record.homeBaseId))
        or nil
    if baseId and bases[baseId] then return bases[baseId] end
    local aff = record and type(record.affiliation) == "table" and record.affiliation or nil
    local colonyId = aff and tostring(aff.communityID or "") or ""
    for _, base in pairs(bases) do
        if type(base) == "table" then
            if baseId and tostring(base.id or "") == baseId then return base end
            if colonyId ~= "" and tostring(base.colonyId or "") == colonyId then
                return base
            end
        end
    end
    return nil
end

---Domain AssignTicket hook for CorpseHaul pull tickets.
---Resolves a real corpse + drop point via findBaseAssignment and queues/assigns
---through WorkService.Commands.Queue + Assign so live and abstract workers use
---the exact single CorpseHaul execution path with zero split state.
local function assignPullTicket(intent)
    if type(intent) ~= "table" or not Work or not Work.Commands
        or not Work.Commands.Queue or not Work.Commands.Assign
    then
        return nil, "CORPSE_HAUL_ASSIGN_UNAVAILABLE"
    end
    local base = resolveBaseForTicket(intent)
    if not base then
        return nil, "CORPSE_HAUL_BASE_NOT_FOUND"
    end
    if Internal.invalidateBaseScanCache then
        Internal.invalidateBaseScanCache(base.id)
    end
    local resolved, resolveErr = findBaseAssignment(
        base, intent.ticketData, intent.npcId)
    if not resolved then
        if PNC.WorkBlackboard
            and type(PNC.WorkBlackboard.RemoveKnownCorpse) == "function"
            and intent.targetKey
        then
            PNC.WorkBlackboard.RemoveKnownCorpse(base.id, intent.targetKey)
        end
        return nil, resolveErr or "NO_CORPSE_IN_SOURCE_REGION"
    end
    local configuration = Internal.configurationFor(base)
    local queued, queueErr = Work.Commands.Queue({
        operation = "CORPSE_HAUL",
        colonyId = base.colonyId,
        factionId = base.factionId,
        baseId = base.id,
        quantity = 1,
        requiredWork = 1,
        priority = 10,
        locationPolicy = {
            start = "HOME",
            execution = "REMOTE",
            returnHome = "HOME",
        },
        phase = "SOURCE_APPROACH",
        payload = {
            haulToken = resolved.haulToken,
            deathMarkerId = resolved.deathMarkerId,
            sourceX = resolved.sourceX,
            sourceY = resolved.sourceY,
            sourceZ = resolved.sourceZ,
            interactionX = resolved.interactionX,
            interactionY = resolved.interactionY,
            interactionZ = resolved.interactionZ,
            dropX = resolved.dropX,
            dropY = resolved.dropY,
            dropZ = resolved.dropZ,
            facilityId = resolved.facilityId,
            destinationRegion = resolved.destinationRegion,
            configurationRevision = configuration and configuration.revision or 0,
        },
    })
    if not queued then
        return nil, queueErr or "CORPSE_HAUL_QUEUE_FAILED"
    end
    local liveOrder = WorkRepository and WorkRepository.Get
        and WorkRepository.Get(queued.id) or nil
    if liveOrder and liveOrder.status == "QUEUED" then
        liveOrder.status = "WAITING_FOR_WORKER"
    end
    local assigned, assignErr = Work.Commands.Assign(queued.id, intent.npcId)
    if assigned ~= true then
        if WorkRepository and type(WorkRepository.Remove) == "function" then
            WorkRepository.Remove(queued.id)
        end
        return nil, assignErr or "CORPSE_HAUL_ASSIGN_FAILED"
    end
    if Internal.invalidateBaseScanCache then
        Internal.invalidateBaseScanCache(base.id)
    end
    if PNC.WorkBlackboard
        and type(PNC.WorkBlackboard.RemoveKnownCorpse) == "function"
        and intent.targetKey
    then
        PNC.WorkBlackboard.RemoveKnownCorpse(base.id, intent.targetKey)
    end
    local finalOrder = Work.Queries and Work.Queries.Get
        and Work.Queries.Get(queued.id) or liveOrder or queued
    return {
        orderId = finalOrder.id,
        sourceRef = finalOrder.id,
        facilityId = finalOrder.facilityId,
        componentId = finalOrder.stationId,
        reservationId = finalOrder.facilityReservationId,
        executionMode = finalOrder.executionMode,
        durableOrder = true,
    }
end

Internal.findBaseAssignment = findBaseAssignment
Internal.queuePendingOrders = queuePendingOrders
Internal.assignPullTicket = assignPullTicket

if PNC.WorkGivers and type(PNC.WorkGivers.Get) == "function" then
    local corpseGiver = PNC.WorkGivers.Get("CorpseHaul")
    if type(corpseGiver) == "table" then
        corpseGiver.AssignTicket = assignPullTicket
    end
end

return Service
