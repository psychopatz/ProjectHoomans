local Presence = PNC.Presence
local Internal = Presence.Internal
local Core = PNC.Core
local Const = PNC.Const
local Registry = PNC.Registry
local PathService = PNC.PathService
local ZombieAggro = PNC.ZombieAggro
local Diagnostics = PNC.PerformanceScalingDiagnostics

local function logFollowerTransition(record, fromState, toState, reason, zombie)
    local orderKind
    if not Diagnostics
        or not Diagnostics.IsFollowerPresenceAuditEnabled
        or Diagnostics.IsFollowerPresenceAuditEnabled() ~= true
        or not Diagnostics.LogFollowerPresence
    then
        return
    end
    orderKind = record.orderSpec and record.orderSpec.kind or nil
    if tostring(orderKind or "") ~= tostring(Const.ORDER_FOLLOW or "follow") then
        return
    end
    Diagnostics.LogFollowerPresence("presence_transition", {
        "npc=" .. tostring(record.id),
        "name=" .. tostring(record.name or "nil"),
        "authority=server",
        "from=" .. tostring(fromState),
        "to=" .. tostring(toState),
        "reason=" .. tostring(reason or "unknown"),
        "order=" .. tostring(orderKind),
        "owner=" .. tostring(record.ownerUsername or "nil"),
        "ownerOnlineID=" .. tostring(record.ownerOnlineID or "nil"),
        "position=" .. tostring(record.x) .. "," .. tostring(record.y)
            .. "," .. tostring(record.z),
        "nearestDistSq=" .. tostring(record.runtime
            and record.runtime.nearestPlayerDistSq or "nil"),
        "bodyPresent=" .. tostring(zombie ~= nil),
        "bodyLease=" .. tostring(record.runtime
            and record.runtime.bodyLease or "nil"),
        "presenceRevision=" .. tostring(record.presenceRevision or "nil"),
    })
end

-- True when `zombie` is provably the body the record currently leases. The
-- registry can keep a stale handle after the engine recycled a removed
-- IsoZombie, and reading position or inventory from an unrelated body corrupts
-- the record and can remove somebody else's body.
local function isLeasedBody(record, zombie)
    local internal = PNC.BodyLifecycle and PNC.BodyLifecycle.Internal
    if not internal or not internal.matchesRecordBody then
        return true
    end
    return internal.matchesRecordBody(record, zombie) == true
end

local function worldAgeHours()
    return getGameTime and getGameTime()
        and getGameTime().getWorldAgeHours
        and getGameTime():getWorldAgeHours() or 0
end

local function notifyAbstraction(record, reason, zombie)
    local entityRef = PNC.EntityRef
        and PNC.EntityRef.ForNPC(record.id) or nil
    if PNC.FactionIncidentService
        and PNC.FactionIncidentService.CleanupEntity
        and entityRef
    then
        PNC.FactionIncidentService.CleanupEntity(
            entityRef,
            worldAgeHours(),
            reason or "target_abstracted"
        )
    end
    if PNC.FactionTelemetry then
        PNC.FactionTelemetry.RecordCallback({
            operation = "npc_abstraction",
            worldAgeHours = worldAgeHours(),
            actorKey = entityRef,
            sourceFactionID = PNC.Factions
                and PNC.Factions.GetFactionID
                and PNC.Factions.GetFactionID(record)
                or nil,
            result = "accepted",
            reason = reason or "abstract",
        })
    end
    if PNC.SocialEncounterTracker
        and PNC.SocialEncounterTracker.OnParticipantLeft
        and PNC.SocialEventHooks
    then
        PNC.SocialEncounterTracker.OnParticipantLeft(
            entityRef,
            PNC.SocialEventHooks.WorldAgeHours(),
            reason or "abstract"
        )
    end
    if PNC.SecondaryChannel
        and type(PNC.SecondaryChannel.ClearForRecord) == "function"
    then
        PNC.SecondaryChannel.ClearForRecord(record, zombie)
    end
    if PNC.AgitationService
        and type(PNC.AgitationService.Clear) == "function"
        and record and record.id ~= nil
    then
        PNC.AgitationService.Clear(record.id)
    end
    if PNC.JointSceneLease
        and type(PNC.JointSceneLease.OnParticipantUnavailable) == "function"
        and record and record.id ~= nil
    then
        PNC.JointSceneLease.OnParticipantUnavailable(record.id, reason or "abstract")
    end
end

local function clearLiveRuntime(record)
    record.runtime.target = nil
    record.runtime.lastPathX = nil
    record.runtime.lastPathY = nil
    record.runtime.roaming = nil
    record.runtime.roamGoalX = nil
    record.runtime.roamGoalY = nil
    record.runtime.roamGoalZ = nil
    record.runtime.presenceHandoffRequested = nil
    record.runtime.presenceHandoffReason = nil
    record.runtime.presenceHandoffAt = nil
end

local function captureInventory(record, zombie)
    local inventoryOk
    local inventoryReason
    if not PNC.Inventory or not PNC.Inventory.CaptureLooseInventory then
        return
    end
    inventoryOk, inventoryReason =
        PNC.Inventory.CaptureLooseInventory(record, zombie)
    if not inventoryOk then
        Core.LogWarn(
            "PNC inventory abstraction failed npc=" .. tostring(record.id)
                .. " reason=" .. tostring(inventoryReason)
        )
    end
end

local function removeLiveBody(record, zombie, reason)
    captureInventory(record, zombie)
    if PNC.Travel and PNC.Travel.Service then
        PNC.Travel.Service.OnAbstracted(record, zombie)
    end
    record.x = zombie:getX()
    record.y = zombie:getY()
    record.z = zombie:getZ()
    if PathService.Commands and PathService.Commands.Reset then
        PathService.Commands.Reset(record, zombie, reason or "abstract")
    else
        PathService.Reset(zombie, record)
    end
    if ZombieAggro and ZombieAggro.ClearForNPCBody then
        ZombieAggro.ClearForNPCBody(zombie)
    end
    return PNC.BodyLifecycle.RemoveLiveBody(record, zombie, reason or "abstract")
end

function Presence.Abstract(record, reason)
    local zombie = Registry.GetLiveZombie(record.id)
    local net = Internal.ResolveNetwork()
    local released = true
    if not Core.IsAuthority()
        or record.presenceState ~= Const.PRESENCE_LIVE
    then
        return false
    end
    if zombie and not isLeasedBody(record, zombie) then
        -- Never read position, inventory or travel state from a handle the
        -- record no longer leases. The body is already gone; the missing-body
        -- lane below still releases the lease and arms the husk ledger.
        zombie = nil
    end
    -- Capture the exact follow/combat state before live runtime is cleared.
    -- The server-side service stores only one compact pending marker; all
    -- player-facing delivery waits for the reusable social meeting gate.
    if tostring(reason or "") == "range_exit"
        and PNC.FollowerAbandonment
        and PNC.FollowerAbandonment.CaptureAtRangeExit
    then
        pcall(
            PNC.FollowerAbandonment.CaptureAtRangeExit,
            record,
            zombie,
            worldAgeHours()
        )
    end
    if PNC.AbstractCombatContinuity
        and type(PNC.AbstractCombatContinuity.OnLiveCombatAbstracted) == "function"
    then
        pcall(
            PNC.AbstractCombatContinuity.OnLiveCombatAbstracted,
            record,
            zombie,
            reason,
            worldAgeHours(),
            Core.Now()
        )
    end
    clearLiveRuntime(record)
    if zombie then
        released = removeLiveBody(record, zombie, reason)
    else
        -- There is no safe body handle to pass to the engine cleanup API in
        -- this branch. Drop only the record-owned navigation state; a stale
        -- engine handle must never be touched after lease loss.
        record.runtime.localNavigation = nil
        record.runtime.pathing = nil
        record.runtime.moveIntent = nil
        if PNC.Travel and PNC.Travel.Service then
            PNC.Travel.Service.OnAbstracted(record, nil)
        end
        released = PNC.BodyLifecycle.RemoveLiveBody(
            record,
            nil,
            reason or "abstract_missing"
        )
    end
    if not released then
        record.runtime = record.runtime or {}
        record.runtime.lifecycle = record.runtime.lifecycle or {}
        record.runtime.lifecycle.phase = "releasing"
        record.runtime.lifecycle.lastReason = reason or "abstract"
        record.runtime.lifecycle.lastError = "body_removal_unverified"
        record.runtime.lifecycle.lastTransitionAt = Core.Now()
        record.runtime.forcePresenceCheck = true
        return false
    end
    if Presence.LogTraversal then
        Presence.LogTraversal(record, "presence_transition", zombie, {
            "from=live",
            "to=abstract",
            "reason=" .. tostring(reason or "abstract"),
        })
    end
    notifyAbstraction(record, reason, zombie)
    record.presenceState = Const.PRESENCE_ABSTRACT
    if PNC.Persistence and PNC.Persistence.CoreProvider
        and type(PNC.Persistence.CoreProvider.SyncPresenceLease) == "function"
    then
        PNC.Persistence.CoreProvider.SyncPresenceLease(
            record,
            nil,
            PsychopatzCore
        )
    end
    record.runtime = record.runtime or {}
    local abstractNow = Core.Now()
    record.runtime.abstractedAt = abstractNow
    if tostring(reason or "") == "range_exit" then
        local graceMs = tonumber(Const.CORE_DEMOTE_GRACE_MS) or 2000
        record.runtime.demoteEligibleAt = abstractNow + graceMs
        local reenterMs = tonumber(Const.RANGE_EXIT_REENTER_COOLDOWN_MS) or 3000
        record.runtime.rangeExitReenterAt = abstractNow + reenterMs
    end
    logFollowerTransition(
        record,
        Const.PRESENCE_LIVE,
        Const.PRESENCE_ABSTRACT,
        reason,
        zombie
    )
    if net and net.BroadcastRemoval then
        net.BroadcastRemoval(record.id, reason or "abstract")
    end
    return true
end
