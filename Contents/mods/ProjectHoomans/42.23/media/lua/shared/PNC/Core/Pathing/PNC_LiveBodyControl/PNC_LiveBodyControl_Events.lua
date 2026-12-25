-- Managed-body scanning, zombie updates, and global event registration.

PNC = PNC or {}
PNC.LiveBodyControl = PNC.LiveBodyControl or {}

local LiveBodyControl = PNC.LiveBodyControl
local Core = PNC.Core
local Diagnostics = PNC.PerformanceScalingDiagnostics
local ActorControl = PNC.ActorControl
local plantProtectionState = setmetatable({}, { __mode = "k" })
local campfireProtectionState = setmetatable({}, { __mode = "k" })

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

local function hasFarmingPlant(square)
    return square and square.hasFarmingPlant
        and square:hasFarmingPlant() == true
end

local function hasLitCampfire(square)
    local objects
    local count
    local i
    local obj
    if not square then
        return false
    end
    if square.hasLitCampfire and square:hasLitCampfire() == true then
        return true
    end
    objects = square.getObjects and square:getObjects() or nil
    count = objects and objects.size and objects:size() or 0
    for i = 0, count - 1 do
        obj = objects:get(i)
        if obj and obj.isCampfire and obj:isCampfire() == true then
            return true
        end
    end
    return false
end

local function isSquareBurning(square)
    local props
    if not square then
        return false
    end
    if square.isFire and square:isFire() == true then
        return true
    end
    props = square.getProperties and square:getProperties() or nil
    if props and props.has and IsoFlagType and IsoFlagType.burning then
        return props:has(IsoFlagType.burning) == true
    end
    return false
end

local function isZombieOnFire(zombie)
    return zombie and zombie.isOnFire and zombie:isOnFire() == true or false
end

local function extinguishZombie(zombie)
    if not zombie then return false end
    if zombie.StopBurning then
        zombie:StopBurning()
        return true
    end
    if zombie.setOnFire then
        zombie:setOnFire(false)
        return true
    end
    return false
end

local function relocateToSquare(zombie, square)
    local x
    local y
    local z
    if not zombie or not square then
        return false
    end
    x = square.getX and square:getX() or nil
    y = square.getY and square:getY() or nil
    z = square.getZ and square:getZ() or zombie:getZ()
    if x == nil or y == nil then
        return false
    end
    if zombie.setX then zombie:setX(x + 0.5) end
    if zombie.setY then zombie:setY(y + 0.5) end
    if zombie.setZ then zombie:setZ(z) end
    if zombie.setCurrent then zombie:setCurrent(square) end
    return true
end

local function findNearbyPlantFreeSquare(zombie, square)
    local cell
    local x
    local y
    local z
    local radius
    local dx
    local dy
    local candidate
    if not zombie or not square or not zombie.getCell
        or not square.getX or not square.getY
    then
        return nil
    end
    cell = zombie:getCell()
    if not cell or not cell.getGridSquare then
        return nil
    end
    x = square:getX()
    y = square:getY()
    z = square.getZ and square:getZ() or math.floor(zombie:getZ())
    for radius = 1, 4 do
        for dx = -radius, radius do
            for dy = -radius, radius do
                if math.abs(dx) == radius or math.abs(dy) == radius then
                    candidate = cell:getGridSquare(x + dx, y + dy, z)
                    if candidate and not hasFarmingPlant(candidate)
                        and not hasLitCampfire(candidate)
                        and not isSquareBurning(candidate)
                        and (not candidate.isFree or candidate:isFree(false))
                    then
                        return candidate
                    end
                end
            end
        end
    end
    return nil
end

local function setPlantProtectionState(zombie, state, square)
    if state then
        state.square = square
        state.x = zombie:getX()
        state.y = zombie:getY()
        state.z = zombie:getZ()
    else
        plantProtectionState[zombie] = {
            square = square,
            x = zombie:getX(),
            y = zombie:getY(),
            z = zombie:getZ(),
        }
    end
end

function LiveBodyControl.ProtectManagedPlant(zombie)
    local square
    local state
    local safeSquare
    local record
    if not zombie or not Core or not Core.IsManagedNPCBody
        or not Core.IsManagedNPCBody(zombie)
    then
        return false
    end
    record = PNC.Registry and PNC.Registry.FindRecordByZombie
        and PNC.Registry.FindRecordByZombie(zombie) or nil
    -- This earlier plant-recovery helper uses authoritative setX/setY/setZ.
    -- Puppet Opera must never be repositioned by it; its movement lease owns
    -- all scene placement and can abort/release if the target square is bad.
    if ActorControl and ActorControl.IsPuppetOwned
        and ActorControl.IsPuppetOwned(record)
    then
        return false
    end
    square = zombie.getSquare and zombie:getSquare() or nil
    if not square then
        return false
    end
    state = plantProtectionState[zombie]
    if not hasFarmingPlant(square) then
        setPlantProtectionState(zombie, state, square)
        return false
    end
    safeSquare = state and state.square or nil
    if not safeSquare or hasFarmingPlant(safeSquare) then
        safeSquare = findNearbyPlantFreeSquare(zombie, square)
    end
    if safeSquare and relocateToSquare(zombie, safeSquare) then
        setPlantProtectionState(zombie, state, safeSquare)
        return true
    end
    return false
end

local function setCampfireProtectionState(zombie, state, square, wasOnFire)
    if state then
        if square ~= nil then
            state.square = square
            state.x = zombie:getX()
            state.y = zombie:getY()
            state.z = zombie:getZ()
        end
        state.wasOnFireOutsideCampfire = wasOnFire == true
    else
        campfireProtectionState[zombie] = {
            square = square,
            x = zombie:getX(),
            y = zombie:getY(),
            z = zombie:getZ(),
            wasOnFireOutsideCampfire = wasOnFire == true,
        }
    end
end

function LiveBodyControl.ProtectManagedCampfire(zombie)
    local square
    local state
    local safeSquare
    local record
    local extinguished = false
    if not zombie or not Core or not Core.IsManagedNPCBody
        or not Core.IsManagedNPCBody(zombie)
    then
        return false
    end
    if zombie.setFireSpreadProbability then
        zombie:setFireSpreadProbability(0)
    end
    if zombie.setFireKillRate then
        zombie:setFireKillRate(0)
    end
    square = zombie.getSquare and zombie:getSquare() or nil
    if not square then
        return false
    end
    state = campfireProtectionState[zombie]
    if not hasLitCampfire(square) then
        local safeCandidate = (not isSquareBurning(square)
            and not hasFarmingPlant(square)) and square or nil
        setCampfireProtectionState(
            zombie,
            state,
            safeCandidate,
            isZombieOnFire(zombie)
        )
        return false
    end
    -- A lit campfire sets IsoFlagType.burning on its tile every tick, which
    -- makes IsoGameCharacter.FireCheck() ignite IsoZombie shells immediately.
    -- Extinguish campfire-only ignition while preserving fire caught elsewhere.
    if isZombieOnFire(zombie)
        and not (state and state.wasOnFireOutsideCampfire == true)
    then
        extinguished = extinguishZombie(zombie)
    end
    record = PNC.Registry and PNC.Registry.FindRecordByZombie
        and PNC.Registry.FindRecordByZombie(zombie) or nil
    if ActorControl and ActorControl.IsPuppetOwned
        and ActorControl.IsPuppetOwned(record)
    then
        return extinguished
    end
    safeSquare = state and state.square or nil
    if not safeSquare
        or hasLitCampfire(safeSquare)
        or isSquareBurning(safeSquare)
        or hasFarmingPlant(safeSquare)
    then
        safeSquare = findNearbyPlantFreeSquare(zombie, square)
    end
    if safeSquare and relocateToSquare(zombie, safeSquare) then
        setCampfireProtectionState(
            zombie,
            state,
            safeSquare,
            state and state.wasOnFireOutsideCampfire == true
        )
        return true
    end
    return extinguished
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
if _lbcTickBus and type(_lbcTickBus.Subscribe) == "function" then
    _lbcTickBus.Subscribe("pnc.live_body_control", LiveBodyControl.OnTick, { priority = 25 })
elseif Events and Events.OnTick then
    if Events.OnTick.Remove then
        Events.OnTick.Remove(LiveBodyControl.OnTick)
    end
    Events.OnTick.Add(LiveBodyControl.OnTick)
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
