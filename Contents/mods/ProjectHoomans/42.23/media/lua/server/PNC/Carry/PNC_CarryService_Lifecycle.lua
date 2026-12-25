if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local CarryService = PNC.CarryService
local Policy = CarryService.Policy
local Runtime = CarryService.Runtime
local I = Runtime.Internal
local CLAIM_TTL_MS = 30000
local nowMs, getAuthority, getClaims, resolveCarrierKey, claimKeyForTarget, actorKeyForCarrier =
    I.nowMs, I.getAuthority, I.getClaims, I.resolveCarrierKey, I.claimKeyForTarget, I.actorKeyForCarrier
local indexCarry, unindexCarry, releaseTargetClaim, wakeMedicalCareForTarget, recordSafeRescueSocialCredit, emitCowardiceAbandonment =
    I.indexCarry, I.unindexCarry, I.releaseTargetClaim, I.wakeMedicalCareForTarget, I.recordSafeRescueSocialCredit, I.emitCowardiceAbandonment

function Runtime.GetByCarrier(carrierRef)
    local key = resolveCarrierKey(carrierRef)
    if not key then return nil end
    return CarryService.ActiveByCarrier[key]
end

function Runtime.GetByTarget(targetNpcId)
    if targetNpcId == nil then return nil end
    return CarryService.ActiveByTarget[tostring(targetNpcId)]
end

function Runtime.GetBySession(sessionId)
    if sessionId == nil then return nil end
    return CarryService.ActiveBySession[tostring(sessionId)]
end

function Runtime.RequestDrop(carrierRef, mode, opts)
    opts = type(opts) == "table" and opts or {}
    local carry = Runtime.GetByCarrier(carrierRef)
        or (type(carrierRef) == "string" and CarryService.ActiveBySession[carrierRef])
        or nil
    if not carry then return false, "carry_not_active" end

    local dropMode = (mode == "emergency") and "emergency" or "graceful"
    local reason = tostring(opts.reason or dropMode)

    -- Hard invariant: forced carries never cowardly abandon.
    if reason == "cowardice_abandon" and carry.forced == true then
        return false, "forced_carry_forbids_cowardice_abandon"
    end

    local auth = getAuthority()
    local session = auth and auth.Sessions and auth.Sessions[carry.sessionId] or nil
    carry.dropRequested = true
    carry.dropMode = dropMode
    carry.dropReason = reason

    if not session or session.closed then
        Runtime.OnSessionClosed(
            session or { sessionId = carry.sessionId },
            dropMode == "emergency"
                and (PNC.Choreography and PNC.Choreography.Phases and PNC.Choreography.Phases.ABORTED or "ABORTED")
                or (PNC.Choreography and PNC.Choreography.Phases and PNC.Choreography.Phases.COMPLETED or "COMPLETED"),
            reason
        )
        return true, "carry_closed_orphan"
    end

    if dropMode == "emergency" then
        if reason == "cowardice_abandon" and carry.carrierKind == "npc" then
            local carrierRecord = PNC.Registry and PNC.Registry.Get
                and PNC.Registry.Get(carry.carrierId) or nil
            local targetRecord = PNC.Registry and PNC.Registry.Get
                and PNC.Registry.Get(carry.targetNpcId) or nil
            emitCowardiceAbandonment(carry, carrierRecord, targetRecord)
        end
        auth.AbortSession(session, reason)
        return true, "emergency_drop"
    end

    local ok, res = auth.RequestGracefulEnd(session, reason)
    return ok, res
end

function Runtime.OnSessionClosed(session, finalPhase, reason, errorText)
    local sessionId = session and tostring(session.sessionId or "") or ""
    if sessionId == "" then return end
    local carry = CarryService.ActiveBySession[sessionId]
    if not carry then return end

    unindexCarry(carry)
    releaseTargetClaim(carry, reason)

    local targetRecord = PNC.Registry and PNC.Registry.Get
        and PNC.Registry.Get(carry.targetNpcId) or nil
    local completedPhase = PNC.Choreography and PNC.Choreography.Phases
        and PNC.Choreography.Phases.COMPLETED or "COMPLETED"
    if finalPhase == completedPhase
        and carry.dropReason ~= "cowardice_abandon"
        and carry.dropMode ~= "emergency"
    then
        recordSafeRescueSocialCredit(carry, targetRecord)
    end
    wakeMedicalCareForTarget(targetRecord)
end

function Runtime.OnTargetRecovered(targetRecord, reason)
    if type(targetRecord) ~= "table" or targetRecord.id == nil then
        return false
    end
    local carry = CarryService.ActiveByTarget[tostring(targetRecord.id)]
    if not carry or carry.dropRequested then return false end
    return Runtime.RequestDrop(carry.carrierId, "graceful", {
        reason = tostring(reason or "target_recovered"),
    })
end

function Runtime.OnCarrierInterrupted(carrierRef, reason)
    local carry = Runtime.GetByCarrier(carrierRef)
    if not carry then return false end
    return Runtime.RequestDrop(carry.carrierId, "emergency", {
        reason = tostring(reason or "carrier_interrupted"),
    })
end

local function isCarrierInBaseSafeZone(carrierRecord)
    if type(carrierRecord) ~= "table" then return false end
    if PNC.HomeDutyService and type(PNC.HomeDutyService.IsInsideHomeZone) == "function" then
        return PNC.HomeDutyService.IsInsideHomeZone(carrierRecord) == true
    end
    local anchor = carrierRecord.homeAnchor
        or (carrierRecord.orderSpec and carrierRecord.orderSpec.homeAnchor)
    if type(anchor) == "table" and anchor.x and anchor.y
        and carrierRecord.x and carrierRecord.y
    then
        local dx = (tonumber(carrierRecord.x) or 0) - (tonumber(anchor.x) or 0)
        local dy = (tonumber(carrierRecord.y) or 0) - (tonumber(anchor.y) or 0)
        local radius = tonumber(anchor.radius) or 6
        return (dx * dx + dy * dy) <= (radius * radius)
    end
    return false
end

function Runtime.Pump(now)
    if CarryService.ActiveCount <= 0 then return end
    now = tonumber(now) or nowMs()
    local claims = getClaims()
    local snapshot = {}
    for _, carry in pairs(CarryService.ActiveBySession) do
        snapshot[#snapshot + 1] = carry
    end
    for i = 1, #snapshot do
        local carry = snapshot[i]
        if CarryService.ActiveBySession[carry.sessionId] == carry then
            if claims and type(claims.Renew) == "function" then
                claims.Renew(carry.claimKey, carry.carrierId, CLAIM_TTL_MS, now)
            end
            local targetRecord = PNC.Registry and PNC.Registry.Get
                and PNC.Registry.Get(carry.targetNpcId) or nil
            if not targetRecord or targetRecord.alive == false then
                Runtime.RequestDrop(carry.carrierId, "emergency", {
                    reason = "target_dead",
                })
            elseif not carry.dropRequested
                and not Policy.IsTargetIncapacitated(targetRecord)
            then
                Runtime.RequestDrop(carry.carrierId, "graceful", {
                    reason = "target_recovered",
                })
            elseif carry.carrierKind == "npc" and not carry.dropRequested then
                local carrierRecord = PNC.Registry and PNC.Registry.Get
                    and PNC.Registry.Get(carry.carrierId) or nil
                if not carrierRecord or carrierRecord.alive == false
                    or Policy.IsTargetIncapacitated(carrierRecord)
                then
                    Runtime.RequestDrop(carry.carrierId, "emergency", {
                        reason = "carrier_incapacitated_or_dead",
                    })
                elseif carry.forced == true
                    and carry.companionMode == "base_return"
                    and isCarrierInBaseSafeZone(carrierRecord)
                then
                    Runtime.RequestDrop(carry.carrierId, "graceful", {
                        reason = "base_zone_dropoff",
                    })
                elseif carry.forced == false
                    and CarryService.FleeRescue
                    and type(CarryService.FleeRescue.TickActiveCarry) == "function"
                then
                    CarryService.FleeRescue.TickActiveCarry(
                        carry,
                        carrierRecord,
                        targetRecord,
                        now
                    )
                end
            end
        end
    end
end

function Runtime.Reset()
    for _, carry in pairs(CarryService.ActiveBySession) do
        releaseTargetClaim(carry, "carry_reset")
    end
    CarryService.ActiveBySession = {}
    CarryService.ActiveByCarrier = {}
    CarryService.ActiveByTarget = {}
    CarryService.ActiveCount = 0
end

