-- Loaded-world reconciliation for live bodies and reanimated corpse bodies.

PNC = PNC or {}
PNC.BodyLifecycle = PNC.BodyLifecycle or {}
PNC.BodyLifecycle.Internal = PNC.BodyLifecycle.Internal or {}

local Lifecycle = PNC.BodyLifecycle
local Internal = Lifecycle.Internal
local Core = PNC.Core
local Const = PNC.Const
local Census = PNC.WorldCensus

function Lifecycle.AuditLoadedBodies(now, force)
    local reg = Internal.registry()
    local cell
    local zombieList
    local zombieArray
    local zombieCount
    local accepted = {}
    local stats = {
        scanned = 0,
        removed = 0,
        deferred = 0,
        rebound = 0,
        duplicates = 0,
        corpses = 0,
        offCensusRetained = 0,
    }
    local i
    local zombie
    local modData
    local npcId
    local kind
    local lease
    local tagVersion
    local record
    local expected
    local deathMarker
    local haulProtected
    now = tonumber(now) or Core.Now()
    if not Core.IsAuthority() or not reg or not reg.EnsureLoaded then
        return stats
    end
    if not force and now < (tonumber(Lifecycle.NextAuditAt) or 0) then
        Internal.pumpPendingCorpses()
        return Lifecycle.LastAudit
    end
    Lifecycle.NextAuditAt = now + (tonumber(Const.BODY_AUDIT_INTERVAL_MS) or 250)
    reg.EnsureLoaded()
    -- A save created before the husk lifecycle existed still contains anonymous
    -- husks whose loss was never observed. Seed those losses once the registry
    -- is available so the reaper can delete the bodies when they stream back.
    if Lifecycle.SeedHuskLedgerFromRecords
        and Lifecycle.HuskLedgerSeeded ~= true
    then
        Lifecycle.SeedHuskLedgerFromRecords(now)
    end
    if Census and Census.GetLifecycleCandidates then
        zombieArray = Census.GetLifecycleCandidates(now, force)
        zombieCount = #zombieArray
    else
        cell = getCell and getCell() or nil
        zombieList = cell and cell.getZombieList and cell:getZombieList() or nil
        zombieCount = zombieList and zombieList:size() or nil
    end
    if zombieCount then
        for i = zombieCount - 1, 0, -1 do
            zombie = zombieArray and zombieArray[i + 1] or zombieList:get(i)
            modData = zombie and zombie.getModData and zombie:getModData() or nil
            haulProtected = modData and modData.PNC_CorpseHaulTaskId
                and PNC.CorpseHaulService
                and PNC.CorpseHaulService.IsLifecycleProtected
                and PNC.CorpseHaulService.IsLifecycleProtected(
                    modData.PNC_CorpseHaulTaskId, zombie) == true
                or false
            local deathMarkerId = modData and (
                not haulProtected and (
                    modData.PNC_DeathMarkerID
                    or tostring(modData.PNC_BodyKind or "") == "corpse"
                        and modData.PNC_UUID
                ) or nil
            ) or nil
            deathMarker = deathMarkerId
                and reg.GetDeathMarker
                and reg.GetDeathMarker(deathMarkerId) or nil
            if Internal.IsProtectedBody
                and Internal.IsProtectedBody(zombie)
            then
                -- Foreign-owned, reanimated-player, or dead/corpse bodies are
                -- outside the live-shell cleanup authority. Their own lane
                -- (or the vanilla engine) owns them; never delete them here.
            elseif haulProtected then
                -- Vanilla grapple reanimates a corpse into a temporary
                -- IsoZombie and copies its ModData. Do not let the ordinary
                -- death-marker audit consume that transient body.
            elseif deathMarker then
                stats.scanned = stats.scanned + 1
                stats.corpses = stats.corpses + 1
                if deathMarker.infected == true
                    and Lifecycle.ReleaseReanimatedNPC
                then
                    Lifecycle.ReleaseReanimatedNPC(deathMarker, zombie)
                else
                    -- An uninfected death marker must never produce a zombie.
                    Internal.removeZombie(zombie)
                    if reg.RemoveDeathMarker then
                        reg.RemoveDeathMarker(deathMarker.id)
                    end
                    stats.removed = stats.removed + 1
                end
            elseif (Core.IsManagedNPCBody
                and Core.IsManagedNPCBody(zombie))
                or (modData and modData.PNC_NPC == true)
            then
                stats.scanned = stats.scanned + 1
                -- Neutralize persisted/earlier bodies before validating their
                -- lease. Invalid bodies are removed below, but they must not
                -- receive even one vanilla attack update during that decision.
                if PNC.LiveBodyControl
                    and PNC.LiveBodyControl.EnforceManagedSafety
                then
                    PNC.LiveBodyControl.EnforceManagedSafety(zombie, "body_audit")
                end
                npcId = modData and modData.PNC_UUID
                    and tostring(modData.PNC_UUID) or nil
                kind = tostring(modData and modData.PNC_BodyKind or "live")
                lease = modData and modData.PNC_BodyLease
                    and tostring(modData.PNC_BodyLease) or nil
                tagVersion = tonumber(modData and modData.PNC_TagVersion)
                record = npcId and reg.Get(npcId) or nil
                if kind == "corpse" and record and record.alive == false then
                    stats.corpses = stats.corpses + 1
                    local infection = record.health and record.health.body and record.health.body.infection or nil
                    if infection and infection.fatal == true and Lifecycle.ReleaseReanimatedNPC then
                        Lifecycle.ReleaseReanimatedNPC(record, zombie)
                    else
                        record.runtime = record.runtime or {}
                        record.runtime.corpseRecoveryAttempts = (tonumber(record.runtime.corpseRecoveryAttempts) or 0) + 1
                        if record.runtime.corpseRecoveryAttempts <= (tonumber(Const.CORPSE_REANIMATE_RETRY_MAX) or 3) then
                            Lifecycle.CreateVanillaCorpse(record, zombie,
                                "corpse_reanimated")
                        else
                            Internal.removeZombie(zombie)
                            Internal.ensureRuntime(record).corpseState = "missing"
                            Internal.mark(record, "corpse", "stale_cleaned", "corpse_recovery_capped", "reanimation_retry_limit")
                        end
                    end
                elseif kind == "live"
                    and record
                    and record.alive ~= false
                    and record.presenceState == Const.PRESENCE_LIVE
                    and record.runtime
                    and record.runtime.bodyLease
                    and lease == tostring(record.runtime.bodyLease)
                    and tagVersion == tonumber(Const.BODY_TAG_VERSION)
                then
                    if not accepted[npcId] then
                        accepted[npcId] = zombie
                        expected = reg.LiveByID and reg.LiveByID[npcId] or nil
                        if expected ~= zombie then
                            reg.LiveByID[npcId] = zombie
                            record.liveBodyOnlineID = Internal.normalizeOnlineID(zombie)
                            stats.rebound = stats.rebound + 1
                        end
                        if record.runtime
                            and record.runtime.bodyReleasePending == true
                        then
                            if Lifecycle.RemoveLiveBody(
                                record,
                                zombie,
                                "audit_release_retry"
                            ) then
                                stats.removed = stats.removed + 1
                            else
                                stats.deferred = stats.deferred + 1
                            end
                        elseif Lifecycle.RefreshLiveBodyIdentity then
                            Lifecycle.RefreshLiveBodyIdentity(
                                record, zombie, "body_audit"
                            )
                        end
                        if record.presenceState == Const.PRESENCE_LIVE
                            and not record.runtime.bodyReleasePending
                        then
                            Internal.ensureRuntime(record).lastAuditAt = now
                            Internal.mark(record, "live", "bound", "body_audit_valid")
                        end
                    else
                        stats.duplicates = stats.duplicates + 1
                        stats.removed = stats.removed + 1
                        Internal.noteCleanup(record, "duplicate", "duplicate_lease_removed")
                        Internal.removeZombie(zombie)
                    end
                else
                    stats.removed = stats.removed + 1
                    if record then
                        Internal.noteCleanup(record, "stale_cleaned", "orphan_body_removed")
                        Internal.mark(record, record.presenceState, "stale_cleaned", "orphan_body_removed")
                    end
                    Internal.removeZombie(zombie)
                end
            end
        end
    end
    if zombieCount then
        reg.ForEach(function(candidate)
            local id = tostring(candidate.id)
            local registered = reg.LiveByID and reg.LiveByID[id] or nil
            if candidate.presenceState == Const.PRESENCE_LIVE and not accepted[id] then
                -- Multiplayer world streaming makes the current lifecycle
                -- census an observation window, not a complete ownership
                -- ledger. A valid attached body may temporarily be absent
                -- from getCell():getZombieList() while another player/chunk
                -- owns the stream. Never convert "not observed this audit"
                -- into "body missing" when the authoritative registry still
                -- points at an attached, lease-matched live body.
                if registered
                    and Internal.isBodyAttached
                    and Internal.isBodyAttached(registered) == true
                    and Internal.matchesRecordBody
                    and Internal.matchesRecordBody(candidate, registered) == true
                then
                    if candidate.runtime then
                        candidate.runtime.bodyLostSince = nil
                    end
                    Internal.ensureRuntime(candidate).lastAuditAt = now
                    Internal.mark(
                        candidate,
                        "live",
                        "bound",
                        "body_audit_off_census"
                    )
                    stats.offCensusRetained =
                        (tonumber(stats.offCensusRetained) or 0) + 1
                else
                    -- Only a genuinely missing/detached or identity-invalid
                    -- handle may release the lease. The verified release lane
                    -- then owns husk-ledger creation and cleanup.
                    if Lifecycle.RemoveLiveBody(
                        candidate,
                        registered,
                        registered and "audit_body_invalid" or "audit_body_missing"
                    ) then
                        stats.removed = stats.removed + 1
                    else
                        stats.deferred = stats.deferred + 1
                    end
                end
            end
        end)
    end
    Internal.pumpPendingCorpses()
    if force or now >= (tonumber(Lifecycle.NextCorpseAuditAt) or 0) then
        Lifecycle.NextCorpseAuditAt = now + (tonumber(Const.CORPSE_AUDIT_INTERVAL_MS) or 1000)
        Internal.auditCorpseBatch(reg)
    end
    Lifecycle.LastAudit = stats
    return stats
end
