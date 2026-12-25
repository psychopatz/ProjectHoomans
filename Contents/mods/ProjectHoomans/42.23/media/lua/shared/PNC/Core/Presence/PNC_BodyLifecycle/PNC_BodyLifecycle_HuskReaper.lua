--[[
    Husk reaper.

    The population manager hands a virtualized shell back as a real IsoZombie
    through VirtualZombieManager.createRealZombieAlways, which fires the
    "OnZombieCreate" Lua event before the body reaches the zombie list. The
    record it came from is consumed by that hand-off, so removing the body here
    deletes the husk permanently.

    This module therefore:
      1. matches every freshly created unmarked body against the husk ledger,
      2. defers the removal to the next pump (the body is not fully registered
         while the create event is still inside the spawn call),
      3. revalidates identity, position and outfit before touching it, and
      4. falls back to a bounded sweep of the loaded census for husks whose
         create event was missed (for example bodies restored by a save load
         before the handler was registered).

    Nothing here can ever remove a body that has PNC ModData or that lacks a
    ledger entry.
]]

PNC = PNC or {}
PNC.BodyLifecycle = PNC.BodyLifecycle or {}
PNC.BodyLifecycle.Internal = PNC.BodyLifecycle.Internal or {}

local Lifecycle = PNC.BodyLifecycle
local Internal = Lifecycle.Internal
local Core = PNC.Core
local Const = PNC.Const

Lifecycle.HuskReaper = Lifecycle.HuskReaper or {
    pending = {},
    reaped = 0,
    dropped = 0,
    failed = 0,
    abandoned = 0,
    orphanReaps = 0,
    droppedReasons = {},
    loggedActive = false,
    lastPumpAt = 0,
    lastSweepAt = 0,
}

require "PNC/Core/Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_HuskReaper_Matching"
local H = Internal.HuskReaper
local noteIncrement = H.NoteIncrement
local noteGauge = H.NoteGauge
local isAuthority = H.IsAuthority
local matchesOrphanedShell = H.MatchesOrphanedShell
local logPumpActive = H.LogPumpActive
local isMarkedBody = H.IsMarkedBody
local isDeadBody = H.IsDeadBody
local bodyIdentity = H.BodyIdentity
local pendingContains = H.PendingContains
local logReap = H.LogReap
local queueHuskReap = H.QueueHuskReap

local function sameLedgerPosition(entry, zombie)
    local radius
    local dx
    local dy
    local dz
    if not entry or not zombie or not zombie.getX then
        return false
    end
    radius = tonumber(Const.HUSK_LEDGER_MATCH_RADIUS) or 2
    dz = (tonumber(zombie:getZ()) or 0) - (tonumber(entry.z) or 0)
    if math.abs(dz) > 1 then
        return false
    end
    dx = (tonumber(zombie:getX()) or 0) - (tonumber(entry.x) or 0)
    dy = (tonumber(zombie:getY()) or 0) - (tonumber(entry.y) or 0)
    return dx * dx + dy * dy <= radius * radius
end

local function matchesPendingStartupSeed(record)
    local entry = record and record.entry or nil
    local queuedIdentity = record and record.identity or nil
    local currentPopulationID
    local expectedPopulationID
    if not entry or tostring(entry.reason or "") ~= "startup_seed"
        or not queuedIdentity
    then
        return false
    end
    -- This fallback is only for the create-event proof that was accepted while
    -- PZ still returned outfit 0. It never turns a later anonymous zombie into
    -- a candidate merely because it occupies an NPC's saved position.
    if queuedIdentity.outfitID ~= nil
        and tonumber(queuedIdentity.outfitID) ~= 0
    then
        return false
    end
    expectedPopulationID = entry.populationId
    if expectedPopulationID ~= nil
        and tostring(expectedPopulationID) ~= ""
        and tostring(expectedPopulationID) ~= "0"
        and Lifecycle.GetBodyPopulationID
    then
        currentPopulationID = Lifecycle.GetBodyPopulationID(record.zombie)
        if currentPopulationID ~= nil
            and tostring(currentPopulationID) ~= tostring(expectedPopulationID)
        then
            return false
        end
    end
    return sameLedgerPosition(entry, record.zombie)
end

local function revalidatePending(record)
    local entry = record.entry
    if not record.zombie or isDeadBody(record.zombie) then
        return false, "body_gone"
    end
    -- removeZombie() deliberately returns true for an already-detached body
    -- so ordinary callers can treat idempotent cleanup as success. That is not
    -- success for a husk: a detached body may already have crossed back into
    -- the population manager, and consuming the ledger here would lose the
    -- only identity that can reclaim its next real-zombie incarnation.
    if Internal.isBodyDetached and Internal.isBodyDetached(record.zombie) then
        return false, "body_gone"
    end
    if isMarkedBody(record.zombie) then
        return false, "body_marked"
    end
    if entry then
        if not Lifecycle.HuskLedgerMatchesEntry(record.zombie, entry) then
            if not matchesPendingStartupSeed(record) then
                return false, "identity_drifted"
            end
            record.reason = tostring(record.reason or "husk_respawn")
                .. "_outfit_rewritten"
        end
        return true
    end
    if not matchesOrphanedShell(record.zombie) then
        return false, "orphan_rule_drifted"
    end
    return true
end

local function removeHusk(record)
    local zombie = record.zombie
    local md = zombie and zombie.getModData and zombie:getModData()
    local npcId = record.entry and record.entry.npcId or nil
    local shellLease = md and tostring(md.PNC_UUID or "") == tostring(npcId)
        and md.PNC_BodyLease or nil
    record.identity = record.identity or bodyIdentity(zombie)
    if Lifecycle.ClearEngineInvulnerability then
        pcall(Lifecycle.ClearEngineInvulnerability, zombie)
    end
    if PNC.LiveBodyControl and PNC.LiveBodyControl.ApplyHumanizedBodyFlags then
        pcall(PNC.LiveBodyControl.ApplyHumanizedBodyFlags, zombie)
    end
    if PNC.LiveBodyControl and PNC.LiveBodyControl.SuppressZombieSounds then
        pcall(PNC.LiveBodyControl.SuppressZombieSounds, zombie)
    end
    local removed = Internal.removeZombie(zombie)
    local detached = removed == true or Internal.isBodyDetached(zombie)
    if Lifecycle.IdentityAudit and Lifecycle.IdentityAudit.RecordRemoval then
        Lifecycle.IdentityAudit.RecordRemoval(
            zombie,
            "husk_reaper_removal",
            record.entry and record.entry.npcId or nil,
            record.reason,
            detached
        )
    end
    if detached
        and PNC.Network
        and PNC.Network.BroadcastBodyRemoval
    then
        PNC.Network.BroadcastBodyRemoval(
            record.entry and record.entry.npcId or nil,
            record.identity and record.identity.outfitID or nil,
            record.identity and record.identity.onlineID or nil,
            record.reason or "husk_reaper_removal",
            shellLease
        )
    end
    return detached
end

local function rearmsEntry(record)
    local entry = record.entry
    if not entry then
        -- Fingerprint matches have no ledger record to restore; a failed
        -- removal is simply retried by the next sweep.
        return
    end
    -- Removal did not take. Keep the loss so a later pump or the loaded sweep
    -- can retry instead of forgetting the husk exists.
    entry.attempts = math.max(0, math.floor(tonumber(entry.attempts) or 0)) + 1
    if entry.attempts > (tonumber(Const.HUSK_REAP_MAX_ATTEMPTS) or 4) then
        -- Stop retrying but keep the loss as a bounded record of an
        -- unreapable husk. It is skipped by matching and expires with the
        -- ledger ttl, so a refusal cannot loop forever.
        if entry.abandoned ~= true then
            entry.abandoned = true
            Lifecycle.HuskReaper.abandoned =
                (tonumber(Lifecycle.HuskReaper.abandoned) or 0) + 1
            noteIncrement("HuskReaper.Abandoned")
            if Core and Core.LogWarn then
                pcall(Core.LogWarn, "PNC husk reap abandoned npc="
                    .. tostring(entry.npcId or "unknown")
                    .. " attempts=" .. tostring(entry.attempts)
                    .. " pos=" .. tostring(math.floor(entry.x))
                    .. "," .. tostring(math.floor(entry.y))
                    .. "," .. tostring(math.floor(entry.z)))
            end
        end
        Lifecycle.HuskLedgerRearm(entry)
        return
    end
    Lifecycle.HuskLedgerRearm(entry)
end

local function processPending(now)
    local reaper = Lifecycle.HuskReaper
    local pending = reaper.pending
    local i = #pending
    local removed = 0
    while i >= 1 do
        local record = pending[i]
        local valid, invalidReason = revalidatePending(record)
        if not valid then
            table.remove(pending, i)
            reaper.dropped = (tonumber(reaper.dropped) or 0) + 1
            local dropKey = tostring(invalidReason or "unknown")
            reaper.droppedReasons[dropKey] =
                (tonumber(reaper.droppedReasons[dropKey]) or 0) + 1
            noteIncrement("HuskReaper.Dropped")
            -- The ledger row stays armed from queue time through every
            -- revalidation outcome. Rearm is retained for compatibility with
            -- older in-memory callers and persists attempt/abandon changes.
            rearmsEntry(record)
            if Core and Core.LogWarn and invalidReason ~= "body_gone" then
                pcall(Core.LogWarn, "PNC husk pending dropped npc="
                    .. tostring(record.entry and record.entry.npcId or "unknown")
                    .. " reason=" .. dropKey
                    .. " outfitID=" .. tostring(
                        record.identity and record.identity.outfitID or "nil")
                    .. " populationID=" .. tostring(
                        record.identity and record.identity.populationID or "nil"))
            end
        elseif removeHusk(record) then
            table.remove(pending, i)
            if record.entry then
                -- Only a verified detach may consume the historical identity.
                Lifecycle.ConsumeHuskEntry(record.entry)
            end
            logReap(record.entry, record.reason, record.identity)
            removed = removed + 1
        else
            table.remove(pending, i)
            reaper.failed = (tonumber(reaper.failed) or 0) + 1
            if Core and Core.LogWarn then
                pcall(Core.LogWarn, "PNC husk removal failed npc="
                    .. tostring(record.entry and record.entry.npcId or "unknown")
                    .. " reason=" .. tostring(record.reason or "unknown")
                    .. " attached=" .. tostring(
                        Internal.isBodyAttached(record.zombie)))
            end
            rearmsEntry(record)
            noteIncrement("HuskReaper.Retry")
        end
        i = i - 1
    end
    noteGauge("HuskReaper.Pending", #pending)
    return removed
end

-- Cache verified ordinary zombies keyed by (ledger, carrier) epoch so ordinary
-- hordes do not pay 4x pcall + Java reflection calls on every tick or sweep.
local clearedOrdinaryZombies = {}
local clearedOrdinaryCount = 0

local function ordinaryCacheEpoch(ledgerCount, carrierCount)
    if ledgerCount == nil then
        ledgerCount = Lifecycle.HuskLedgerCount
            and Lifecycle.HuskLedgerCount() or 0
    end
    if carrierCount == nil then
        carrierCount = Lifecycle.ShellCarrierCount
            and Lifecycle.ShellCarrierCount() or 0
    end
    return ledgerCount * 65536 + carrierCount
end

local function markOrdinaryZombieCleared(zombie, epoch)
    if clearedOrdinaryCount >= 2048 then
        clearedOrdinaryZombies = {}
        clearedOrdinaryCount = 0
    end
    if clearedOrdinaryZombies[zombie] == nil then
        clearedOrdinaryCount = clearedOrdinaryCount + 1
    end
    clearedOrdinaryZombies[zombie] = epoch
end

local function sweepLoadedHusks(now)
    local census = PNC.WorldCensus
    local bodies
    local found = 0
    local i
    if not census or not census.GetAll then
        return 0
    end
    local ledgerCount = Lifecycle.HuskLedgerCount
        and Lifecycle.HuskLedgerCount() or 0
    local carrierCount = Lifecycle.ShellCarrierCount
        and Lifecycle.ShellCarrierCount() or 0
    local carrierRule = carrierCount > 0
    if ledgerCount <= 0 and not carrierRule then
        return 0
    end
    bodies = census.GetAll(now, false)
    if type(bodies) ~= "table" then
        return 0
    end
    local epoch = ordinaryCacheEpoch(ledgerCount, carrierCount)
    for i = 1, #bodies do
        local zombie = bodies[i]
        if zombie and clearedOrdinaryZombies[zombie] ~= epoch
            and not isDeadBody(zombie)
            and not isMarkedBody(zombie)
            and not pendingContains(zombie)
        then
            local entry = ledgerCount > 0 and Lifecycle.FindHuskEntry
                and Lifecycle.FindHuskEntry(zombie) or nil
            if entry then
                if queueHuskReap(zombie, entry, "loaded_husk_sweep") then
                    found = found + 1
                end
            elseif matchesOrphanedShell(zombie)
                and queueHuskReap(zombie, nil, "orphaned_shell_sweep")
            then
                found = found + 1
            else
                markOrdinaryZombieCleared(zombie, epoch)
            end
        end
    end
    if found > 0 then
        noteIncrement("HuskReaper.SweepFound")
    end
    return found
end

--[[
    Server pump. Expires ledger entries, then revalidates and removes queued
    husks, then (throttled) sweeps the loaded census for missed husks.
]]
function Lifecycle.PumpHuskReaper(now, force)
    local reaper = Lifecycle.HuskReaper
    local interval = tonumber(Const.HUSK_REAP_PUMP_INTERVAL_MS) or 250
    local sweepInterval = tonumber(Const.HUSK_REAP_SWEEP_INTERVAL_MS) or 5000
    local removed
    now = tonumber(now) or (Core and Core.Now and Core.Now()) or 0
    if force ~= true and now < ((tonumber(reaper.lastPumpAt) or 0) + interval) then
        return reaper.lastResult
    end
    reaper.lastPumpAt = now
    if Lifecycle.PumpHuskLedger then
        Lifecycle.PumpHuskLedger(now)
    end
    logPumpActive()
    if not isAuthority() then
        return reaper.lastResult
    end
    removed = processPending(now)
    if now >= ((tonumber(reaper.lastSweepAt) or 0) + sweepInterval) then
        reaper.lastSweepAt = now
        removed = removed + sweepLoadedHusks(now)
        if removed > 0 then
            removed = removed + processPending(now)
        end
    end
    reaper.lastResult = removed
    return removed
end

function Lifecycle.BuildHuskReaperDiagnostics()
    local reaper = Lifecycle.HuskReaper
    return {
        pending = #reaper.pending,
        reaped = tonumber(reaper.reaped) or 0,
        dropped = tonumber(reaper.dropped) or 0,
        failed = tonumber(reaper.failed) or 0,
        abandoned = tonumber(reaper.abandoned) or 0,
        orphanReaps = tonumber(reaper.orphanReaps) or 0,
        droppedReasons = reaper.droppedReasons,
        active = reaper.loggedActive == true,
    }
end

--[[
    Load marker.

    Written once at load so a log always shows whether the husk lane exists,
    even in a session where no husk is ever reclaimed. `pump` additionally
    proves the per-tick pump link when it runs (see logPumpActive).
]]
if Core and Core.LogInfo then
    pcall(Core.LogInfo, "PNC husk lifecycle loaded reaper="
        .. tostring(Lifecycle.PumpHuskReaper ~= nil)
        .. " ledger=" .. tostring(Lifecycle.FindHuskEntry ~= nil)
        .. " factory=" .. tostring(Lifecycle.SpawnLiveBody ~= nil))
end

if Events and Events.OnZombieCreate and Events.OnZombieCreate.Add then
    if Events.OnZombieCreate.Remove then
        pcall(Events.OnZombieCreate.Remove, Lifecycle.OnZombieCreate)
    end
    Events.OnZombieCreate.Add(Lifecycle.OnZombieCreate)
end

-- Save/chunk loads can miss OnZombieCreate, and creation can precede outfit
-- initialization. Recognize durable carriers at the update boundary too;
-- removal still waits for the existing authority-owned, revalidated pump.
function Lifecycle.OnHuskZombieUpdate(zombie)
    if Internal.SpawnInProgress == true or not isAuthority()
        or not zombie
    then
        return
    end
    local epoch = ordinaryCacheEpoch()
    if clearedOrdinaryZombies[zombie] == epoch then
        return
    end
    if isMarkedBody(zombie) or isDeadBody(zombie) then
        return
    end
    if matchesOrphanedShell(zombie) then
        Lifecycle.OnZombieCreate(zombie, "husk_zombie_update")
        return
    end
    markOrdinaryZombieCleared(zombie, epoch)
end

if PNC.ZombieUpdateDispatcher and PNC.ZombieUpdateDispatcher.Subscribe then
    PNC.ZombieUpdateDispatcher.Subscribe("body_lifecycle.husk_reaper", Lifecycle.OnHuskZombieUpdate, {
        scope = "ordinary",
        priority = 20,
    })
elseif Events and Events.OnZombieUpdate and Events.OnZombieUpdate.Add then
    if Events.OnZombieUpdate.Remove then
        Events.OnZombieUpdate.Remove(Lifecycle.OnHuskZombieUpdate)
    end
    Events.OnZombieUpdate.Add(Lifecycle.OnHuskZombieUpdate)
end
