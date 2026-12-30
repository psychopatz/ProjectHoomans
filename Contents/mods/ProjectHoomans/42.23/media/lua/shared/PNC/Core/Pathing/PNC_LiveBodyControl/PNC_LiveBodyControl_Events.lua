-- Managed-body scanning, zombie updates, and global event registration.

PNC = PNC or {}
PNC.LiveBodyControl = PNC.LiveBodyControl or {}

local LiveBodyControl = PNC.LiveBodyControl
local Core = PNC.Core
local Diagnostics = PNC.PerformanceScalingDiagnostics
local ActorControl = PNC.ActorControl

require "PNC/Core/Pathing/PNC_LiveBodyControl/PNC_LiveBodyControl_TileProtection"

local function canAdvanceNative(record, zombie)
    local bodyLifecycle = PNC.BodyLifecycle
    if not record then return false end
    if record.presenceState
        and record.presenceState ~= (PNC.Const
            and PNC.Const.PRESENCE_LIVE or "live")
    then
        return false
    end
    if bodyLifecycle and bodyLifecycle.MatchesRecordBody then
        return bodyLifecycle.MatchesRecordBody(record, zombie) == true
    end
    return true
end

function LiveBodyControl.ScanLoadedManagedBodies(source)
    local census = PNC.WorldCensus
    local repaired = 0
    local i
    if census and type(census.GetManaged) == "function" then
        local managed = census.GetManaged(
            Core and Core.Now and Core.Now() or nil,
            false
        )
        for i = 1, #(managed or {}) do
            if LiveBodyControl.EnforceManagedSafety(
                managed[i],
                source or "loaded_scan"
            ) then
                repaired = repaired + 1
            end
        end
    else
        local cell = getCell and getCell() or nil
        local zombies = cell and cell.getZombieList and cell:getZombieList() or nil
        if not zombies then return 0 end
        for i = 0, zombies:size() - 1 do
            if LiveBodyControl.EnforceManagedSafety(
                zombies:get(i),
                source or "loaded_scan"
            ) then
                repaired = repaired + 1
            end
        end
    end
    if repaired > 0 and Core and Core.LogDebug then
        Core.LogDebug("human_safety_scan source=" .. tostring(source)
            .. " managed=" .. tostring(repaired))
    end
    return repaired
end

local lastTileProtectionCheck = setmetatable({}, { __mode = "k" })

local function shouldRunTileProtection(zombie, now)
    local x = zombie.getX and math.floor(tonumber(zombie:getX()) or 0) or 0
    local y = zombie.getY and math.floor(tonumber(zombie:getY()) or 0) or 0
    local z = zombie.getZ and math.floor(tonumber(zombie:getZ()) or 0) or 0
    local prev = lastTileProtectionCheck[zombie]
    if prev and prev.x == x and prev.y == y and prev.z == z
        and now >= prev.at and (now - prev.at) < 250
    then
        return false
    end
    if prev then
        prev.x, prev.y, prev.z, prev.at = x, y, z, now
    else
        lastTileProtectionCheck[zombie] = { x = x, y = y, z = z, at = now }
    end
    return true
end

function LiveBodyControl.OnZombieUpdate(zombie)
    local record
    local navigation
    local now
    local animation = PNC.Animation
    local canPump = true
    local isManagedFn
    if not zombie then return end
    isManagedFn = (PNC.Core and PNC.Core.IsManagedNPCBody)
        or (Core and Core.IsManagedNPCBody)
    if isManagedFn and not isManagedFn(zombie) then
        return
    end
    --[[
        Engine climb guard, placed before the managed-safety gate on purpose.

        A shell that gate rejects - a duplicate replicated body, a lease
        mismatch, a body whose ModData is only partially present - still runs
        vanilla IsoZombie.updateInternal(), which reaches tryThump() ->
        climbThroughWindow() -> dropHeavyItems() and sends the player-only
        PlayerDropHeldItems/Equip packets for a zombie. Clearing heavy hand
        items for every PNC shell with a climbable window ahead removes the only
        reason that packet path fires.
    ]]
    if isManagedFn and LiveBodyControl.ClearHeavyItemsForClimbAhead then
        LiveBodyControl.ClearHeavyItemsForClimbAhead(zombie)
    end
    if not LiveBodyControl.EnforceManagedSafety(
        zombie,
        "zombie_update",
        isManagedFn ~= nil
    ) then
        return
    end
    if Core and (not Core.IsAuthority or Core.IsAuthority()) then
        if Core.ProtectVisualClothingFromFall then
            Core.ProtectVisualClothingFromFall(zombie)
        end
        local protectNow = Core.Now and Core.Now() or 0
        if shouldRunTileProtection(zombie, protectNow) then
            LiveBodyControl.ProtectManagedCampfire(zombie)
            LiveBodyControl.ProtectManagedPlant(zombie)
        end
    end
    if Diagnostics then
        Diagnostics.Increment("LiveAbstract.ManagedBodyUpdates")
    end
    if Core
        and Core.IsAuthority
        and Core.IsAuthority()
        and not LiveBodyControl.IsMultiplayer()
        and PNC.Registry
        and PNC.Registry.FindRecordByZombie
        and PNC.EnginePathPlanner
        and PNC.EnginePathPlanner.PumpFrame
    then
        record = PNC.Registry.FindRecordByZombie(zombie)
        if record and canAdvanceNative(record, zombie) then
            navigation = record.runtime
                and record.runtime.localNavigation or nil
            if PNC.EnginePathPlanner.Internal
                and PNC.EnginePathPlanner.Internal.RecordNativeHandoff
            then
                PNC.EnginePathPlanner.Internal.RecordNativeHandoff(
                    record,
                    zombie,
                    "zombie_update_before_pump",
                    navigation,
                    "boundary=OnZombieUpdate"
                )
            end
            if Diagnostics
                and record.presenceState == PNC.Const.PRESENCE_ABSTRACT
            then
                Diagnostics.Increment("LiveAbstract.AbstractBodyUpdates")
            end
            canPump = not ActorControl
                or not ActorControl.IsPuppetOwned
                or not ActorControl.IsPuppetOwned(record)
                or ActorControl.CanPump(record)
            if canPump then
                -- Guard vanilla fence/vault entry BEFORE PumpFrame invokes
                -- PathFindBehavior2:update(), because Behavior2 can otherwise
                -- enter player-only ClimbOverFenceState and throw an NPE on
                -- an IsoZombie before the post-pump guard runs.
                local pathLane = record and record.runtime
                    and record.runtime.pathing or nil
                local prePassageBlocked = false
                if LiveBodyControl.BlockVanillaPassage then
                    prePassageBlocked = LiveBodyControl.BlockVanillaPassage(
                        zombie,
                        pathLane,
                        Core and Core.Now and Core.Now() or 0
                    ) == true
                end
                if not prePassageBlocked then
                    PNC.EnginePathPlanner.PumpFrame(record, zombie)
                end
                if record and record.runtime then
                    record.runtime._prePassageBlockedFrame = prePassageBlocked
                end
                if PNC.EnginePathPlanner.ReconcileNativeMovementOwner then
                    PNC.EnginePathPlanner.ReconcileNativeMovementOwner(
                        zombie,
                        record,
                        "after_pump"
                    )
                end
                navigation = record.runtime
                    and record.runtime.localNavigation or nil
                now = Core.Now and Core.Now() or 0
                if navigation
                    and navigation.controllerMode == "behavior2_move"
                    and navigation.nativeActive == true
                    and animation
                    and animation.SyncLocomotion
                    and (
                        navigation.lastNativeLocomotionSyncAt == nil
                        or now - navigation.lastNativeLocomotionSyncAt >= 100
                    )
                then
                    -- Native Behavior2 is advanced here in single-player, so
                    -- its locomotion presentation must be synchronized here
                    -- as well. The scheduler is deliberately not allowed to
                    -- write Walk/Idle between these frames.
                    navigation.lastNativeLocomotionSyncAt = now
                    animation.SyncLocomotion(zombie, record)
                end
            end
        end
    end
    if record and not canAdvanceNative(record, zombie) then
        -- A body callback can arrive after Presence.Abstract detached its
        -- lease. Do not let the trailing owner fences or passage guards
        -- resurrect native movement for that stale body.
        return
    end
    -- The single-player planner can touch native state after the shared
    -- safety pass. Reapply only the target/lunge boundary here; do not reset
    -- arbitrary action state, because PNC may currently own a traversal
    -- animation or a native movement lease. The final owner fence only
    -- releases a stale WalkToward owner when Behavior2 already has path2.
    if LiveBodyControl.EnforceManagedNativeIntent then
        LiveBodyControl.EnforceManagedNativeIntent(zombie)
    end
    if PNC.EnginePathPlanner
        and PNC.EnginePathPlanner.ReconcileNativeMovementOwner
    then
        PNC.EnginePathPlanner.ReconcileNativeMovementOwner(
            zombie,
            record,
            "after_managed_intent"
        )
    end
    -- This runs before IsoZombie.updateInternal() reaches its post-event
    -- tryThump() call. If vanilla sees a window on the feeler tile, stop the
    -- zombie movement state here so it cannot enter the player-only climb
    -- implementation.
    local passageBlocked = false
    local alreadyBlockedPrePump = record and record.runtime
        and record.runtime._prePassageBlockedFrame == true or false
    if record and record.runtime then
        record.runtime._prePassageBlockedFrame = nil
    end
    if not alreadyBlockedPrePump and LiveBodyControl.BlockVanillaPassage then
        local pathLane = record and record.runtime
            and record.runtime.pathing or nil
        passageBlocked = LiveBodyControl.BlockVanillaPassage(
            zombie,
            pathLane,
            Core and Core.Now and Core.Now() or 0
        ) == true
    end
    -- Only re-reconcile the native movement owner if BlockVanillaPassage
    -- actually touched the body; otherwise after_managed_intent already
    -- left the owner clean for this frame.
    if passageBlocked
        and PNC.EnginePathPlanner
        and PNC.EnginePathPlanner.ReconcileNativeMovementOwner
    then
        PNC.EnginePathPlanner.ReconcileNativeMovementOwner(
            zombie,
            record,
            "after_passage_guard"
        )
    end
    if record
        and PNC.EnginePathPlanner.Internal
        and PNC.EnginePathPlanner.Internal.RecordNativeHandoff
    then
        PNC.EnginePathPlanner.Internal.RecordNativeHandoff(
            record,
            zombie,
            "zombie_update_after_callbacks",
            record.runtime and record.runtime.localNavigation or nil,
            "boundary=OnZombieUpdate"
        )
    end
end

function LiveBodyControl.OnTick()
    if Core and Core.RestoreVisualClothingFallProtection then
        Core.RestoreVisualClothingFallProtection()
    end
end

function LiveBodyControl.OnWeaponHitCharacter(attacker, target)
    if not Core or not Core.IsAuthority
        or not Core.IsAuthority()
        or not Core.IsManagedNPCBody
        or not Core.IsManagedNPCBody(target)
    then
        return
    end
    if Core.ProtectVisualClothingFromFall then
        Core.ProtectVisualClothingFromFall(target)
    end
end

function LiveBodyControl.OnWorldReady()
    LiveBodyControl.ScanLoadedManagedBodies("world_ready")
end

if PNC.ZombieUpdateDispatcher and PNC.ZombieUpdateDispatcher.Subscribe then
    PNC.ZombieUpdateDispatcher.Subscribe("live_body_control", LiveBodyControl.OnZombieUpdate, {
        scope = "managed",
        priority = 30,
    })
elseif Events and Events.OnZombieUpdate then
    if Events.OnZombieUpdate.Remove then
        Events.OnZombieUpdate.Remove(LiveBodyControl.OnZombieUpdate)
    end
    Events.OnZombieUpdate.Add(LiveBodyControl.OnZombieUpdate)
end
local _lbcTickBus = PsychopatzCore and PsychopatzCore.TickBus or nil
if not _lbcTickBus then
    local ok, mod = pcall(require, "PsychopatzCore/Events/PC_TickBus")
    _lbcTickBus = (PsychopatzCore and PsychopatzCore.TickBus)
        or (ok and type(mod) == "table" and mod.TickBus) or nil
end
if _lbcTickBus and type(_lbcTickBus.Subscribe) == "function" then
    _lbcTickBus.Subscribe("pnc.live_body_control", LiveBodyControl.OnTick, { priority = 25 })
end
if Events and Events.OnWeaponHitCharacter then
    if Events.OnWeaponHitCharacter.Remove then
        Events.OnWeaponHitCharacter.Remove(
            LiveBodyControl.OnWeaponHitCharacter
        )
    end
    Events.OnWeaponHitCharacter.Add(
        LiveBodyControl.OnWeaponHitCharacter
    )
end
if Events and Events.OnGameStart then
    if Events.OnGameStart.Remove then
        Events.OnGameStart.Remove(LiveBodyControl.OnWorldReady)
    end
    Events.OnGameStart.Add(LiveBodyControl.OnWorldReady)
end
if Events and Events.OnServerStarted then
    if Events.OnServerStarted.Remove then
        Events.OnServerStarted.Remove(LiveBodyControl.OnWorldReady)
    end
    Events.OnServerStarted.Add(LiveBodyControl.OnWorldReady)
end
