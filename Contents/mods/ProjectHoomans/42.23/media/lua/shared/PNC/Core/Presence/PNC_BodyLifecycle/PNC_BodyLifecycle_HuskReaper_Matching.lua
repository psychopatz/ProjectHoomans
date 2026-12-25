-- Husk identification, ledger matching, pending queueing, and OnZombieCreate handler.

PNC = PNC or {}
PNC.BodyLifecycle = PNC.BodyLifecycle or {}
PNC.BodyLifecycle.Internal = PNC.BodyLifecycle.Internal or {}

local Lifecycle = PNC.BodyLifecycle
local Internal = Lifecycle.Internal
local Core = PNC.Core
local Const = PNC.Const

local H = Internal.HuskReaper or {}
Internal.HuskReaper = H

local function noteIncrement(name)
    local diagnostics = PNC.PerformanceScalingDiagnostics
    if diagnostics and diagnostics.Increment then
        pcall(diagnostics.Increment, name)
    end
end

local function noteGauge(name, value)
    local diagnostics = PNC.PerformanceScalingDiagnostics
    if diagnostics and diagnostics.SetGauge then
        pcall(diagnostics.SetGauge, name, value)
    end
end

local function isAuthority()
    return Core and Core.IsAuthority and Core.IsAuthority() == true
end

--[[
    The fallback predicate lives on the ledger so the reclaim and debug census
    agree. It is positive-only: a learned PNC carrier id is required. An
    unmarked body with no carrier or ledger identity remains ordinary/unknown
    and is never deleted by this lane.
]]
local function matchesOrphanedShell(zombie)
    return Lifecycle.IsOrphanedShell
        and Lifecycle.IsOrphanedShell(zombie) == true
end

local function logPumpActive()
    local reaper = Lifecycle.HuskReaper
    if reaper.loggedActive == true then
        return
    end
    reaper.loggedActive = true
    if Core and Core.LogInfo then
        pcall(Core.LogInfo, "PNC husk reaper pump active ledgerEntries="
            .. tostring(Lifecycle.HuskLedgerCount
                and Lifecycle.HuskLedgerCount() or 0)
            .. " orphansEnabled=" .. tostring(
            Lifecycle.ShellCarrierCount
                and Lifecycle.ShellCarrierCount() or 0))
    end
end

local function zombieModData(zombie)
    if not zombie or not zombie.getModData then
        return nil
    end
    local ok, modData = pcall(zombie.getModData, zombie)
    if ok then
        return modData
    end
    return nil
end

local function isProtectedBody(zombie)
    local ownership
    local ok
    local value
    if not zombie then
        return false
    end
    if zombie.isReanimatedPlayer then
        ok, value = pcall(zombie.isReanimatedPlayer, zombie)
        if ok and value == true then
            return true
        end
    end
    ownership = PNC.Compatibility and PNC.Compatibility.ActorOwnership
    if ownership and ownership.IsForeignOwned then
        ok, value = pcall(ownership.IsForeignOwned, zombie)
        if ok and value == true then
            return true
        end
    end
    return false
end

-- Any PNC marker means the body is ours or a restored shell. Those are owned by
-- the registry/audit lanes and must never be reaped here.
local function isMarkedBody(zombie)
    if isProtectedBody(zombie) then
        return true
    end
    local modData = zombieModData(zombie)
    if PNC.Core and PNC.Core.IsManagedNPCBody
        and PNC.Core.IsManagedNPCBody(zombie)
    then
        return true
    end
    if not modData then
        return false
    end
    return modData.PNC_UUID ~= nil
        or modData.PNC_NPC == true
        or modData.PNC_Owner ~= nil
        or modData.PNC_PersistedShell == true
        or modData.PNC_BodyLease ~= nil
        or modData.PNC_TagVersion ~= nil
        or modData.PNC_DeathMarkerID ~= nil
end

local function isDeadBody(zombie)
    if not zombie.isDead then
        return false
    end
    local ok, dead = pcall(zombie.isDead, zombie)
    return ok and dead == true
end

local function bodyIdentity(zombie)
    local outfitID
    local populationID
    local onlineID
    local ok
    if not zombie then
        return {}
    end
    if zombie.getPersistentOutfitID then
        ok, outfitID = pcall(zombie.getPersistentOutfitID, zombie)
        if not ok then outfitID = nil end
    end
    if Lifecycle.GetBodyPopulationID then
        ok, populationID = pcall(Lifecycle.GetBodyPopulationID, zombie)
        if not ok then populationID = nil end
    end
    if Internal.normalizeOnlineID then
        ok, onlineID = pcall(Internal.normalizeOnlineID, zombie)
        if not ok then onlineID = nil end
    elseif zombie.getOnlineID then
        ok, onlineID = pcall(zombie.getOnlineID, zombie)
        if not ok then onlineID = nil end
    end
    return {
        outfitID = outfitID,
        populationID = populationID,
        onlineID = onlineID,
        x = zombie.getX and zombie:getX() or nil,
        y = zombie.getY and zombie:getY() or nil,
        z = zombie.getZ and zombie:getZ() or nil,
    }
end

local function pendingContains(zombie)
    local pending = Lifecycle.HuskReaper.pending
    local i
    for i = 1, #pending do
        if pending[i].zombie == zombie then
            return true
        end
    end
    return false
end

local function findLoadedHuskForRecord(npcId, entries, now)
    local census = PNC.WorldCensus
    local bodies
    local entry
    local zombie
    local i
    local j
    if not census or not census.GetAll then
        return nil
    end
    bodies = census.GetAll(now or Core.Now(), false)
    if type(bodies) ~= "table" then
        return nil
    end
    for i = 1, #entries do
        entry = entries[i]
        if entry and tostring(entry.npcId or "") == tostring(npcId)
        then
            for j = 1, #bodies do
                zombie = bodies[j]
                if zombie and not isDeadBody(zombie)
                    and not isMarkedBody(zombie)
                    and Lifecycle.HuskLedgerMatchesEntry
                    and Lifecycle.HuskLedgerMatchesEntry(
                        zombie, entry, true
                    )
                then
                    return true
                end
            end
        end
    end
    return false
end

function Lifecycle.HasPendingHuskForRecord(npcId)
    local id = npcId ~= nil and tostring(npcId) or nil
    local ledger
    local hasLedgerEntry = false
    local hasBlockingLedgerEntry = false
    local loadedHusk
    local i
    local pending
    if not id then
        return false
    end
    if Lifecycle.HuskLedgerCount then
        Lifecycle.HuskLedgerCount()
    end
    ledger = Lifecycle.HuskLedger
    for i = 1, #(ledger and ledger.entries or {}) do
        if ledger.entries[i]
            and tostring(ledger.entries[i].npcId or "") == id
        then
            hasLedgerEntry = true
            if tostring(ledger.entries[i].reason or "") ~= "startup_seed"
            then
                hasBlockingLedgerEntry = true
            end
        end
    end
    pending = Lifecycle.HuskReaper.pending
    for i = 1, #pending do
        if pending[i].entry
            and tostring(pending[i].entry.npcId or "") == id
        then
            return true, "pending_reap"
        end
    end
    if not hasLedgerEntry then
        return false, "no_ledger_entry"
    end
    loadedHusk = findLoadedHuskForRecord(
        id,
        ledger.entries,
        Core and Core.Now and Core.Now() or 0
    )
    if loadedHusk == true then
        return true, "loaded_husk"
    end
    if loadedHusk == nil and hasBlockingLedgerEntry then
        -- Fail closed if the loaded-world census is unavailable. A persisted
        -- non-seed loss is not enough to block when the census is healthy, but
        -- spawning while the world cannot be inspected could duplicate a husk.
        return true, "census_unavailable"
    end
    -- The ledger row remains armed for a future population-manager respawn,
    -- but it does not prove that a husk is currently loaded. Allow the NPC to
    -- materialize now; OnZombieCreate will still reclaim a later match.
    return false, "ledger_only"
end

local function logReap(entry, reason, identity)
    local reaper = Lifecycle.HuskReaper
    local count = (tonumber(reaper.reaped) or 0) + 1
    reaper.reaped = count
    Lifecycle.HuskLedger.reaped = (tonumber(Lifecycle.HuskLedger.reaped) or 0) + 1
    noteIncrement("HuskReaper.Reaped")
    if not (Core and Core.LogInfo) then
        return
    end
    if count <= 5 or count % 20 == 0 then
        pcall(Core.LogInfo, "PNC husk reaped npc="
            .. tostring(entry and entry.npcId or "unknown")
            .. " count=" .. tostring(count)
            .. " pos=" .. tostring(entry and math.floor(entry.x) or "?")
            .. "," .. tostring(entry and math.floor(entry.y) or "?")
            .. "," .. tostring(entry and math.floor(entry.z) or "?")
            .. " reason=" .. tostring(reason or "husk_respawn")
            .. " outfitID=" .. tostring(identity and identity.outfitID or "nil")
            .. " populationID=" .. tostring(
                identity and identity.populationID or "nil")
            .. " onlineID=" .. tostring(identity and identity.onlineID or "nil")
            .. " detached=true")
    end
end

--[[
    Queue a matched husk for removal on the next pump.

    The ledger entry remains armed until removal is verified. The engine can
    virtualize this body again before the next pump; consuming the row here
    would lose the NPC association and turn the next return into an unknown
    anonymous shell. pendingContains() prevents duplicate queueing while the
    body is pending.
]]
local function queueHuskReap(zombie, entry, reason)
    local reaper = Lifecycle.HuskReaper
    local pending = reaper.pending
    local identity
    if not zombie then
        return false
    end
    if not entry and not matchesOrphanedShell(zombie) then
        return false
    end
    -- Positive identity proof is already established here. Neutralize the
    -- body before it reaches the next NPC combat tick while removal waits for
    -- the safe post-create pump.
    if Lifecycle.ClearEngineInvulnerability then
        pcall(Lifecycle.ClearEngineInvulnerability, zombie)
    end
    if Internal.clearBodyCombat then
        pcall(Internal.clearBodyCombat, zombie)
    end
    -- Queue pressure must never leave an identified shell able to bite.
    -- Existing pending bodies are neutralized again if the engine reset AI.
    if pendingContains(zombie)
        or #pending >= (tonumber(Const.HUSK_REAP_PENDING_MAX) or 32)
    then
        return false
    end
    if not entry then
        reaper.orphanReaps = (tonumber(reaper.orphanReaps) or 0) + 1
        noteIncrement("HuskReaper.OrphanQueued")
    end
    identity = bodyIdentity(zombie)
    if Core and Core.LogInfo then
        pcall(Core.LogInfo, "PNC husk identified npc="
            .. tostring(entry and entry.npcId or "unknown")
            .. " reason=" .. tostring(reason or "husk_respawn")
            .. " outfitID=" .. tostring(identity.outfitID or "nil")
            .. " populationID=" .. tostring(identity.populationID or "nil")
            .. " onlineID=" .. tostring(identity.onlineID or "nil")
            .. " pos=" .. tostring(identity.x or "nil") .. ","
            .. tostring(identity.y or "nil") .. ","
            .. tostring(identity.z or "nil"))
    end
    pending[#pending + 1] = {
        zombie = zombie,
        entry = entry,
        reason = reason or "husk_respawn",
        attempts = 0,
        identity = identity,
    }
    noteGauge("HuskReaper.Pending", #pending)
    return true
end

local function scrubRecycledPoolState(zombie)
    local strippedTokens = Lifecycle.StripLiveShellIdentityTokens
        and Lifecycle.StripLiveShellIdentityTokens(zombie) or 0
    if strippedTokens <= 0 then
        return
    end
    local container = zombie.getInventory and zombie:getInventory() or nil
    if container and container.removeAllItems then
        container:removeAllItems()
    end
    if zombie.clearVariable then
        zombie:clearVariable("PNCActor")
        zombie:clearVariable("PNCLive")
    elseif zombie.setVariable then
        zombie:setVariable("PNCActor", false)
        zombie:setVariable("PNCLive", false)
    end
    if Internal.SpawnInProgress ~= true then
        if zombie.setUseless then
            zombie:setUseless(false)
        end
        if zombie.setNoTeeth then
            zombie:setNoTeeth(false)
        end
    end
end

function Lifecycle.OnZombieCreate(zombie, source)
    local ledgerCount
    if not zombie or isDeadBody(zombie) then
        return
    end
    -- OnZombieCreate only fires from VirtualZombieManager.createRealZombieAlways
    -- (never from save/chunk deserialization). Any live-shell token present on a
    -- newly popped IsoZombie is stale pool garbage from VirtualZombieManager's
    -- reusableZombies queue because IsoZombie.resetForReuse() leaves inventory
    -- and useless untouched. Skip when called from OnHuskZombieUpdate fallback.
    if source ~= "husk_zombie_update" then
        scrubRecycledPoolState(zombie)
    end
    if Internal.SpawnInProgress == true then
        -- Our own body: it is about to be stamped with PNC identity.
        return
    end
    if not isAuthority() then
        return
    end
    if isMarkedBody(zombie) then
        return
    end
    ledgerCount = Lifecycle.HuskLedgerCount
        and Lifecycle.HuskLedgerCount() or 0
    if ledgerCount > 0 then
        local entry = Lifecycle.FindHuskEntry
            and Lifecycle.FindHuskEntry(zombie) or nil
        if entry then
            queueHuskReap(zombie, entry, "husk_respawn")
            return
        end
    end
    -- A missed ledger callback can still be recovered by the positive carrier
    -- fingerprint. Do not use the current zombie-spawn setting as ownership
    -- evidence: ordinary zombies may be present in an existing save.
    if matchesOrphanedShell(zombie)
    then
        queueHuskReap(zombie, nil, "orphaned_shell")
    end
end

H.NoteIncrement = noteIncrement
H.NoteGauge = noteGauge
H.IsAuthority = isAuthority
H.MatchesOrphanedShell = matchesOrphanedShell
H.LogPumpActive = logPumpActive
H.IsMarkedBody = isMarkedBody
H.IsDeadBody = isDeadBody
H.BodyIdentity = bodyIdentity
H.PendingContains = pendingContains
H.LogReap = logReap
H.QueueHuskReap = queueHuskReap
