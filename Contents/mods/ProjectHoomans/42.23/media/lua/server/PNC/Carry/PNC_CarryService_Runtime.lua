-- Authoritative runtime for Incapacitated Carry & Emergent Flee-Rescue.
--
-- Owns active carry indexing, atomic PNC.Tasking.Claims locking, Puppet Opera
-- session binding, graceful vs. emergency drops, mid-carry recovery, combat
-- interrupts, base-zone drop-off, and social/medical close hooks.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

PNC = PNC or {}
PNC.CarryService = PNC.CarryService or {}

local CarryService = PNC.CarryService
local Policy = CarryService.Policy
    or require "PNC/Carry/PNC_CarryService_Policy"
local Runtime = CarryService.Runtime or {}
CarryService.Runtime = Runtime

CarryService.ActiveBySession = CarryService.ActiveBySession or {}
CarryService.ActiveByCarrier = CarryService.ActiveByCarrier or {}
CarryService.ActiveByTarget = CarryService.ActiveByTarget or {}
CarryService.ActiveCount = tonumber(CarryService.ActiveCount) or 0

local CLAIM_TTL_MS = 30000

local function nowMs()
    return PNC.Core and PNC.Core.Now and tonumber(PNC.Core.Now()) or 0
end

local function getAuthority()
    return PNC.Choreography and PNC.Choreography.Authority or nil
end

local function getClaims()
    return PNC.Tasking and PNC.Tasking.Claims or nil
end

local function playerCarrierKey(player)
    if not player then return nil end
    local auth = getAuthority()
    if auth and auth.Internal and type(auth.Internal.ownerID) == "function" then
        return "player:" .. tostring(auth.Internal.ownerID(player))
    end
    if player.getOnlineID then
        local oid = tonumber(player:getOnlineID())
        if oid and oid >= 0 then
            return "player:online:" .. tostring(oid)
        end
    end
    if player.getUsername then
        local uname = tostring(player:getUsername() or "")
        if uname ~= "" then return "player:user:" .. uname end
    end
    return "player:" .. tostring(player)
end

local function resolveCarrierKey(carrierRef)
    if type(carrierRef) == "string" then
        return carrierRef
    end
    if type(carrierRef) == "table" then
        if carrierRef.id ~= nil then
            return tostring(carrierRef.id)
        end
        if carrierRef.getUsername or carrierRef.getOnlineID then
            return playerCarrierKey(carrierRef)
        end
    end
    if type(carrierRef) == "userdata" then
        return playerCarrierKey(carrierRef)
    end
    return nil
end

local function claimKeyForTarget(targetNpcId)
    return "carry:" .. tostring(targetNpcId)
end

local function actorKeyForCarrier(carry)
    if not carry then return nil end
    if carry.carrierKind == "npc" then
        return "npc:" .. tostring(carry.carrierId)
    end
    if carry.carrierKind == "player" and carry.ownerPlayer then
        if PNC.PlayerCharacters
            and type(PNC.PlayerCharacters.GetEntityKey) == "function"
        then
            return PNC.PlayerCharacters.GetEntityKey(carry.ownerPlayer)
        end
        if carry.ownerPlayer.getUsername then
            local u = tostring(carry.ownerPlayer:getUsername() or "")
            if u ~= "" then return "player:" .. u end
        end
    end
    return nil
end

local function indexCarry(carry)
    if CarryService.ActiveBySession[carry.sessionId] == nil then
        CarryService.ActiveCount = CarryService.ActiveCount + 1
    end
    CarryService.ActiveBySession[carry.sessionId] = carry
    CarryService.ActiveByCarrier[carry.carrierId] = carry
    CarryService.ActiveByTarget[carry.targetNpcId] = carry
end

local function unindexCarry(carry)
    if not carry then return end
    if CarryService.ActiveBySession[carry.sessionId] == carry then
        CarryService.ActiveBySession[carry.sessionId] = nil
        CarryService.ActiveCount = math.max(0, CarryService.ActiveCount - 1)
    end
    if CarryService.ActiveByCarrier[carry.carrierId] == carry then
        CarryService.ActiveByCarrier[carry.carrierId] = nil
    end
    if CarryService.ActiveByTarget[carry.targetNpcId] == carry then
        CarryService.ActiveByTarget[carry.targetNpcId] = nil
    end
end

local function acquireTargetClaim(targetNpcId, carrierKey, at)
    local claims = getClaims()
    local key = claimKeyForTarget(targetNpcId)
    if not claims or type(claims.Acquire) ~= "function" then
        if CarryService.ActiveByTarget[tostring(targetNpcId)] then
            return false, "target_already_carried", key
        end
        return true, nil, key
    end
    local ok, res = claims.Acquire(key, carrierKey, {
        domain = "carry",
        ttlMs = CLAIM_TTL_MS,
        at = at,
        metadata = { targetNpcId = tostring(targetNpcId) },
    })
    if not ok then
        return false, tostring(res or "RESOURCE_CLAIMED"), key
    end
    return true, nil, key
end

local function releaseTargetClaim(carry, reason)
    if not carry or not carry.claimKey then return end
    local claims = getClaims()
    if claims and type(claims.Release) == "function" then
        claims.Release(carry.claimKey, carry.carrierId, reason or "carry_closed")
    end
end

local function wakeMedicalCareForTarget(targetRecord)
    if not targetRecord or targetRecord.alive == false then return end
    if not Policy.IsTargetIncapacitated(targetRecord) then return end
    if PNC.MedicalCareService
        and type(PNC.MedicalCareService.RequestNPC) == "function"
    then
        PNC.MedicalCareService.RequestNPC(targetRecord, {
            source = "carry_dropped",
            sourceRef = tostring(targetRecord.id) .. ":incapacitated",
            severity = 100,
            priority = 100,
            incapacitated = true,
        })
    end
end

local function recordSafeRescueSocialCredit(carry, targetRecord)
    if not carry or not targetRecord then return end
    if carry.carrierKind == "npc" then
        local carrierRecord = PNC.Registry and PNC.Registry.Get
            and PNC.Registry.Get(carry.carrierId) or nil
        if not Policy.IsAlliedPair(carrierRecord, targetRecord) then
            return
        end
    elseif carry.carrierKind == "player" then
        -- Never award rescue credit for carrying a downed hostile.
        if tostring(targetRecord.tacticalClass or "")
            == tostring(PNC.Const and PNC.Const.TACTICAL_CLASS_HOSTILE or "hostile")
        then
            return
        end
    end
    local hooks = PNC.SocialEventHooks
    if hooks and type(hooks.RecordRescueContribution) == "function" then
        local actorKey = actorKeyForCarrier(carry)
        if actorKey then
            hooks.RecordRescueContribution(targetRecord, actorKey)
        end
    end
end

local function emitCowardiceAbandonment(carry, carrierRecord, targetRecord)
    if not carry or not carrierRecord or not targetRecord then return end
    local adapter = PNC.KnowledgeSocialEventAdapter
    if adapter and type(adapter.RecordSocialEvent) == "function" then
        adapter.RecordSocialEvent({
            eventType = "abandoned_in_combat",
            actorId = tostring(carrierRecord.id),
            targetId = tostring(targetRecord.id),
            source = "carry_cowardice_abandon",
        })
    elseif PNC.SocialEventHooks
        and type(PNC.SocialEventHooks.EmitSocialEvent) == "function"
    then
        PNC.SocialEventHooks.EmitSocialEvent(
            "abandoned_in_combat",
            carrierRecord,
            targetRecord,
            { source = "carry_cowardice_abandon" }
        )
    end
    local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
    if beats and type(beats.EmitEvent) == "function" then
        beats.EmitEvent("carry_cowardice_abandon", {
            speakerId = tostring(carrierRecord.id),
            targetId = tostring(targetRecord.id),
        })
    end
end

function Runtime.StartPlayerCarry(player, targetNpcId, opts)
    opts = type(opts) == "table" and opts or {}
    local targetId = tostring(targetNpcId or "")
    if targetId == "" then return false, "target_id_missing" end

    local carrierKey = playerCarrierKey(player)
    if not carrierKey then return false, "player_missing" end
    if CarryService.ActiveByCarrier[carrierKey] then
        return false, "carrier_already_carrying"
    end
    if CarryService.ActiveByTarget[targetId] then
        return false, "target_already_carried"
    end

    local registry = PNC.Registry
    local targetRecord = registry and registry.Get and registry.Get(targetId) or nil
    local targetBody = registry and registry.GetLiveZombie
        and registry.GetLiveZombie(targetId) or nil
    local ok, reason = Policy.CanPlayerCarryTarget(player, targetRecord, targetBody)
    if not ok then return false, reason end

    local auth = getAuthority()
    if not auth or type(auth.StartGameplaySession) ~= "function" then
        return false, "choreography_authority_unavailable"
    end

    local at = nowMs()
    local claimed, claimErr, claimKey = acquireTargetClaim(targetId, carrierKey, at)
    if not claimed then
        return false, claimErr
    end

    local style = Policy.SelectCarryStyle(player, targetRecord, opts)
    local blueprintId, bpErr = Policy.ResolveBlueprintId("player", style)
    if not blueprintId then
        local claims = getClaims()
        if claims and claims.Release then
            claims.Release(claimKey, carrierKey, "blueprint_invalid")
        end
        return false, bpErr
    end

    local started, sessionOrErr = auth.StartGameplaySession(player, {
        blueprintId = blueprintId,
        actors = {
            actor_1 = "__local_player__",
            actor_2 = targetId,
        },
        loop = false,
    })
    if not started or type(sessionOrErr) ~= "table" then
        local claims = getClaims()
        if claims and claims.Release then
            claims.Release(claimKey, carrierKey, "session_start_failed")
        end
        return false, tostring(sessionOrErr or "carry_session_start_failed")
    end

    local carry = {
        sessionId = tostring(sessionOrErr.sessionId),
        style = style,
        blueprintId = blueprintId,
        carrierKind = "player",
        carrierId = carrierKey,
        ownerPlayer = player,
        targetNpcId = targetId,
        forced = true,
        source = "player_self",
        claimKey = claimKey,
        startedAt = at,
        nextResolveCheckAt = at + Policy.RESOLVE_CHECK_INTERVAL_MS,
        dropRequested = false,
        dropMode = nil,
        dropReason = nil,
    }
    indexCarry(carry)
    return true, carry
end

function Runtime.StartNPCCarry(carrierNpcId, targetNpcId, opts)
    opts = type(opts) == "table" and opts or {}
    local carrierId = tostring(carrierNpcId or "")
    local targetId = tostring(targetNpcId or "")
    if carrierId == "" then return false, "carrier_id_missing" end
    if targetId == "" then return false, "target_id_missing" end

    if CarryService.ActiveByCarrier[carrierId] then
        return false, "carrier_already_carrying"
    end
    if CarryService.ActiveByTarget[carrierId] then
        return false, "carrier_is_being_carried"
    end
    if CarryService.ActiveByTarget[targetId] then
        return false, "target_already_carried"
    end

    local registry = PNC.Registry
    local carrierRecord = registry and registry.Get and registry.Get(carrierId) or nil
    local carrierBody = registry and registry.GetLiveZombie
        and registry.GetLiveZombie(carrierId) or nil
    local targetRecord = registry and registry.Get and registry.Get(targetId) or nil
    local targetBody = registry and registry.GetLiveZombie
        and registry.GetLiveZombie(targetId) or nil

    local ok, reason
    if opts.player ~= nil and opts.source == "player_order" then
        ok, reason = Policy.CanCompanionCarryTarget(
            opts.player,
            carrierRecord,
            carrierBody,
            targetRecord,
            targetBody
        )
    else
        ok, reason = Policy.CanNPCCarryTarget(
            carrierRecord,
            carrierBody,
            targetRecord,
            targetBody
        )
    end
    if not ok then return false, reason end

    local auth = getAuthority()
    if not auth or type(auth.StartAutonomousSession) ~= "function" then
        return false, "choreography_authority_unavailable"
    end

    local at = nowMs()
    local claimed, claimErr, claimKey = acquireTargetClaim(targetId, carrierId, at)
    if not claimed then
        return false, claimErr
    end

    local style = Policy.SelectCarryStyle(carrierRecord, targetRecord, opts)
    local blueprintId, bpErr = Policy.ResolveBlueprintId("npc", style)
    if not blueprintId then
        local claims = getClaims()
        if claims and claims.Release then
            claims.Release(claimKey, carrierId, "blueprint_invalid")
        end
        return false, bpErr
    end

    local started, sessionOrErr = auth.StartAutonomousSession({
        blueprintId = blueprintId,
        actors = {
            actor_1 = carrierId,
            actor_2 = targetId,
        },
        loop = false,
        ownerPrefix = "system:carry:",
    })
    if not started or type(sessionOrErr) ~= "table" then
        local claims = getClaims()
        if claims and claims.Release then
            claims.Release(claimKey, carrierId, "session_start_failed")
        end
        return false, tostring(sessionOrErr or "carry_session_start_failed")
    end

    -- Holster carrier weapon immediately on carry start.
    if PNC.CombatStance and type(PNC.CombatStance.Clear) == "function" then
        PNC.CombatStance.Clear(carrierRecord)
    end

    local forced = opts.forced == true
    local source = tostring(opts.source or (forced and "player_order" or "ai_flee_rescue"))
    local carry = {
        sessionId = tostring(sessionOrErr.sessionId),
        style = style,
        blueprintId = blueprintId,
        carrierKind = "npc",
        carrierId = carrierId,
        ownerPlayer = opts.player,
        targetNpcId = targetId,
        forced = forced,
        source = source,
        companionMode = forced and Policy.GetCompanionCarryMode(carrierRecord) or nil,
        claimKey = claimKey,
        startedAt = at,
        nextResolveCheckAt = at + Policy.RESOLVE_CHECK_INTERVAL_MS,
        dropRequested = false,
        dropMode = nil,
        dropReason = nil,
    }
    indexCarry(carry)
    return true, carry
end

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

return Runtime
