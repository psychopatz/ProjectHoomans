-- Authority-owned handoff from a managed infected corpse to one ordinary
-- engine zombie. Once spawned, PNC removes every control tag and safeguard and
-- permanently releases the zombie to vanilla AI and multiplayer replication.

PNC = PNC or {}
PNC.BodyLifecycle = PNC.BodyLifecycle or {}
PNC.BodyLifecycle.Internal = PNC.BodyLifecycle.Internal or {}

local Lifecycle = PNC.BodyLifecycle
local Internal = Lifecycle.Internal
local Core = PNC.Core
local Const = PNC.Const

local CONTROL_MODDATA_KEYS = {
    "PNC_Owner", "PNC_OwnerVersion",
    "PNC_NPC", "PNC_UUID", "PNC_BodyKind", "PNC_BodyLease", "PNC_MPBound",
    "PNC_CorpseToken", "PNC_TagVersion", "PNC_PersistedShell",
    "PNC_ShellVersion", "PNC_ShellCarrier", "PNC_ShellCarrierVersion",
    "PNC_BaseOutfit", "PNC_LiveBodyInstanceID",
    "PNC_LiveBodyOnlineID", "PNC_AggroNPCId", "PNC_AggroNPCUntil",
    "PNC_AggroPathAt", "PNC_AggroPathX", "PNC_AggroPathY",
    "PNC_BumpReleaseAt", "PNC_BumpReleasePending", "PNC_CombatReaction",
    "PNC_LastAttackAt", "PNC_ZombieID", "PNC_ClientAttackKey",
    "PNC_ClientHandsKey", "PNC_ClientHumanVisualAt", "PNC_ClientMotionKey",
    "PNC_ClientSpecialKey", "PNC_ClientTreatmentSoundKey",
    "PNC_ClientBandageCompletionKey",
    "PNC_CommandAckRevision", "PNC_CommandAckToken",
    "PNC_ClientVisualKey", "PNC_DebugAnimCycleKey",
    "PNC_DebugAnimCycleStartAt", "PNC_DeathMarkerID", "PNC_DeathName",
    "PNC_ReanimatedFrom", "PNC_ReanimatedFromVersion",
}

local CONTROL_VARIABLES = {
    "PNCLive", "PNCActor", "PNCAnim", "PNCMoveAnim", "PNCWalkType",
    "PNCPrimary", "PNCSecondary", "PNCPrimaryType", "PNCImmediateAnim",
    "PNCAnimSpeed", "PNCEngineWalkType", "PNCMoving", "PNCIsRunning",
    "PNCIsCrawling", "PNCAlertLevel", "PNCPosture", "PNCSecondaryState",
    "NoLungeTarget", "NoLungeAttack",
}

local function setBoolean(zombie, methodName, value)
    local method = zombie and zombie[methodName] or nil
    if method then method(zombie, value) end
end

local function clearManagedState(record, zombie)
    local modData = zombie and zombie.getModData and zombie:getModData() or nil
    local i
    if modData then
        for i = 1, #CONTROL_MODDATA_KEYS do
            modData[CONTROL_MODDATA_KEYS[i]] = nil
        end
        modData.PNC_ReanimatedFrom = tostring(record.id)
        modData.PNC_ReanimatedFromVersion = 1
        modData.PNC_ReanimatedName = tostring(
            record.name or record.displayName or "Unknown NPC"
        )
        local factionId = record.factionID
            or (record.affiliation and record.affiliation.factionID)
            or nil
        if factionId and tostring(factionId) ~= "" then
            modData.PNC_ReanimatedFactionId = tostring(factionId)
        end
        if record.colonyOwned == true or record.recruited == true then
            modData.PNC_ReanimatedColonyOwned = true
        end
        if record.ownerOnlineID ~= nil then
            modData.PNC_ReanimatedOwnerOnlineID = tonumber(record.ownerOnlineID)
        end
        if record.ownerUsername and tostring(record.ownerUsername) ~= "" then
            modData.PNC_ReanimatedOwnerUsername = tostring(record.ownerUsername)
        end
        if record.abstractGroupId and tostring(record.abstractGroupId) ~= "" then
            modData.PNC_ReanimatedGroupId = tostring(record.abstractGroupId)
        end
    end
    for i = 1, #CONTROL_VARIABLES do
        if zombie.clearVariable then
            zombie:clearVariable(CONTROL_VARIABLES[i])
        elseif zombie.setVariable then
            zombie:setVariable(CONTROL_VARIABLES[i], false)
        end
    end
end

-- Single canonical turned-ally identity resolver shared by ZombieObservation,
-- CombatConstraints, CombatResolution, KillBridge, and Preview Hub.
-- Checks ModData first, then falls back once to ExtractIdentityFromContainer
-- (which safely reads both IsoDeadBody:getContainer() and IsoZombie:getInventory()).
function Lifecycle.ResolveReanimatedIdentity(obj, opts)
    if not obj then return nil end
    opts = type(opts) == "table" and opts or nil
    local md = obj.getModData and obj:getModData() or nil
    if type(md) == "table"
        and md.PNC_ReanimatedFrom ~= nil
        and tostring(md.PNC_ReanimatedFrom) ~= ""
    then
        return {
            id = tostring(md.PNC_ReanimatedFrom),
            name = tostring(md.PNC_ReanimatedName or "Unknown NPC"),
            displayName = tostring(md.PNC_ReanimatedName or "Unknown NPC"),
            factionID = md.PNC_ReanimatedFactionId,
            ownerOnlineID = md.PNC_ReanimatedOwnerOnlineID ~= nil and tonumber(md.PNC_ReanimatedOwnerOnlineID) or nil,
            ownerUsername = md.PNC_ReanimatedOwnerUsername,
            abstractGroupId = md.PNC_ReanimatedGroupId,
            colonyOwned = md.PNC_ReanimatedColonyOwned == true,
            putDown = md.PNC_ReanimatedPutDown == true,
            identitySource = tostring(md.PNC_ReanimatedIdentitySource or "ModData"),
            x = obj.getX and tonumber(obj:getX()) or 0,
            y = obj.getY and tonumber(obj:getY()) or 0,
            z = obj.getZ and tonumber(obj:getZ()) or 0,
        }
    end
    local allowCard = not (opts and opts.skipCardFallback == true)
    if allowCard
        and type(Lifecycle.ExtractIdentityFromContainer) == "function"
        and (type(md) ~= "table" or md.PNC_ReanimatedCardChecked ~= true or (opts and opts.forceCardCheck == true))
    then
        if type(md) == "table" then
            md.PNC_ReanimatedCardChecked = true
        end
        local card = Lifecycle.ExtractIdentityFromContainer(obj)
        if card and card.id and card.id ~= "" then
            if type(md) == "table" then
                md.PNC_ReanimatedFrom = card.id
                md.PNC_ReanimatedName = card.name
                md.PNC_ReanimatedIdentitySource = "PNC_IDCard"
                if card.factionID then md.PNC_ReanimatedFactionId = card.factionID end
                if card.ownerOnlineID ~= nil then md.PNC_ReanimatedOwnerOnlineID = card.ownerOnlineID end
                if card.ownerUsername then md.PNC_ReanimatedOwnerUsername = card.ownerUsername end
                if card.colonyOwned == true then md.PNC_ReanimatedColonyOwned = true end
            end
            return {
                id = card.id,
                name = card.name,
                displayName = card.name,
                factionID = card.factionID,
                ownerOnlineID = card.ownerOnlineID,
                ownerUsername = card.ownerUsername,
                colonyOwned = card.colonyOwned == true,
                putDown = type(md) == "table" and md.PNC_ReanimatedPutDown == true or false,
                identitySource = "PNC_IDCard",
                x = obj.getX and tonumber(obj:getX()) or 0,
                y = obj.getY and tonumber(obj:getY()) or 0,
                z = obj.getZ and tonumber(obj:getZ()) or 0,
            }
        end
    end
    return nil
end

-- Unified authority handler when a reanimated former NPC zombie is killed by
-- EITHER an NPC (CombatResolution_Zombie) OR a player (KillBridge.OnZombieDead).
-- Idempotently stamps PNC_ReanimatedPutDown (which Build 42 copies onto the new
-- IsoDeadBody), keeps containers explored (no vanilla zombie loot injection),
-- and fires the mercy-kill dialogue beat through one single pipeline.
function Lifecycle.OnReanimatedZombieKilled(victim, killerActor, opts)
    if not victim then return false, "missing_victim" end
    opts = type(opts) == "table" and opts or {}
    local md = victim.getModData and victim:getModData() or nil
    if type(md) == "table" and md.PNC_ReanimatedPutDownHandled == true then
        return true, "already_handled"
    end
    local identity = Lifecycle.ResolveReanimatedIdentity(victim)
    if not identity then
        return false, "not_reanimated_npc"
    end
    local now = tonumber(opts.now) or (Core and Core.Now and Core.Now()) or 0
    local vx = tonumber(opts.x) or identity.x
    local vy = tonumber(opts.y) or identity.y
    local vz = tonumber(opts.z) or identity.z
    if type(md) == "table" then
        md.PNC_ReanimatedPutDownHandled = true
        md.PNC_ReanimatedPutDown = true
        md.PNC_ReanimatedPutDownAt = now
        if opts.killerKind == "player" and killerActor then
            local uname = killerActor.getUsername and killerActor:getUsername() or nil
            md.PNC_ReanimatedPutDownBy = uname and ("player:" .. tostring(uname)) or "player"
        elseif type(killerActor) == "table" and killerActor.id then
            md.PNC_ReanimatedPutDownBy = tostring(killerActor.id)
        end
    end
    if Internal.markCorpseContainersExplored then
        Internal.markCorpseContainersExplored(victim)
    else
        local inv = (victim.getContainer and victim:getContainer())
            or (victim.getInventory and victim:getInventory()) or nil
        if inv and inv.setExplored then inv:setExplored(true) end
    end
    local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
    if beats and type(beats.OnTurnedAllyPutDown) == "function" then
        local speaker = nil
        if opts.killerKind ~= "player" and type(killerActor) == "table" and killerActor.id then
            speaker = killerActor
        elseif PNC.SpatialIndex and type(PNC.SpatialIndex.QueryNPCs) == "function" then
            -- Player put down a turned comrade: pick a nearby standing witness
            -- from the same faction/owner/squad to deliver the mercy-kill beat.
            local near = PNC.SpatialIndex.QueryNPCs(vx, vy, 18) or {}
            local bestDistSq = math.huge
            for i = 1, #near do
                local cand = near[i]
                if type(cand) == "table" and cand.alive ~= false
                    and tostring(cand.id or "") ~= identity.id
                    and not (cand.health and cand.health.state == "incapacitated")
                then
                    local cFid = cand.factionID or (cand.affiliation and cand.affiliation.factionID)
                    local sameTeam = (cFid and identity.factionID and tostring(cFid) == tostring(identity.factionID))
                        or (cand.ownerOnlineID ~= nil and identity.ownerOnlineID ~= nil
                            and tonumber(cand.ownerOnlineID) == tonumber(identity.ownerOnlineID))
                        or (cand.colonyOwned == true and identity.colonyOwned == true)
                    if sameTeam then
                        local dx = (tonumber(cand.x) or vx) - vx
                        local dy = (tonumber(cand.y) or vy) - vy
                        local dSq = (dx * dx) + (dy * dy)
                        if dSq < bestDistSq then
                            bestDistSq = dSq
                            speaker = cand
                        end
                    end
                end
            end
        end
        if speaker then
            pcall(beats.OnTurnedAllyPutDown, speaker, {
                id = identity.id,
                name = identity.name,
                factionID = identity.factionID,
                ownerOnlineID = identity.ownerOnlineID,
                colonyOwned = identity.colonyOwned,
                x = vx,
                y = vy,
                z = vz,
            }, now)
        end
    end
    return true, "reanimated_put_down"
end

function Lifecycle.IsReanimationDue(record)
    local markerRuntime
    if record and record.infected ~= nil then
        markerRuntime = PNC.Registry and PNC.Registry.GetDeathMarkerRuntime
            and PNC.Registry.GetDeathMarkerRuntime(record.id) or nil
        return record.infected == true
            and markerRuntime
            and Core.Now() >= (tonumber(markerRuntime.reanimateAt) or 0)
            or false
    end
    local infection = record and record.health and record.health.body
        and record.health.body.infection or nil
    local reanimateAt = tonumber(infection and infection.reanimateAtWorldHour)
    return record and record.alive == false
        and infection and infection.fatal == true
        and reanimateAt and reanimateAt > 0
        and Internal.worldHour() >= reanimateAt or false
end

function Lifecycle.ReleaseReanimatedNPC(record, zombie)
    if not record or not zombie or not Core.IsAuthority() then return false end
    clearManagedState(record, zombie)
    if PNC.SecondaryChannel
        and type(PNC.SecondaryChannel.ClearForRecord) == "function"
    then
        -- clearManagedState already removed PNCAlertLevel/PNCPosture/PNCSecondaryState via clearVariable;
        -- ClearForRecord frees record.runtime.secondaryChannel and stops any active voice playback.
        PNC.SecondaryChannel.ClearForRecord(record)
    end
    if PNC.AgitationService
        and type(PNC.AgitationService.Clear) == "function"
        and record.id ~= nil
    then
        PNC.AgitationService.Clear(record.id)
    end
    if PNC.JointSceneLease
        and type(PNC.JointSceneLease.OnParticipantUnavailable) == "function"
        and record.id ~= nil
    then
        PNC.JointSceneLease.OnParticipantUnavailable(record.id, "reanimated")
    end

    -- Restore only the safeguards used to make the managed IsoZombie harmless.
    -- Do not normalize its posture, reanimation state, health, speed, target,
    -- or animation variables: corpse:reanimate() owns those vanilla states.
    setBoolean(zombie, "setUseless", false)
    setBoolean(zombie, "setNoTeeth", false)
    setBoolean(zombie, "setZombiesDontAttack", false)
    setBoolean(zombie, "setInvincible", false)
    if PNC.Registry and PNC.Registry.GetDeathMarker
        and PNC.Registry.GetDeathMarker(record.id)
        and PNC.Registry.RemoveDeathMarker
    then
        PNC.Registry.RemoveDeathMarker(record.id)
    elseif record.health and PNC.Registry then
        if PNC.Network and PNC.Network.BroadcastRemoval then
            PNC.Network.BroadcastRemoval(record.id, "zombified")
        end
        if PNC.Registry.RemoveRecord then PNC.Registry.RemoveRecord(record.id) end
    end
    return true
end

function Lifecycle.SpawnReanimatedZombie(record, corpse)
    local state
    local now
    local retryAt
    local x
    local y
    local z
    local outfit
    local femaleChance
    local zombieList
    local zombie
    local usedCorpseReanimation = false
    if not record or not corpse or not Core.IsAuthority() then
        return false, "not_authority_or_missing"
    end
    if not Lifecycle.IsReanimationDue(record) then return false, "not_due" end

    state = PNC.Registry and PNC.Registry.GetDeathMarkerRuntime
        and PNC.Registry.GetDeathMarkerRuntime(record.id)
        or Internal.ensureRuntime(record)
    now = Core.Now()
    retryAt = tonumber(state.nextReanimationSpawnAt) or 0
    if state.reanimationSpawned == true then return false, "already_spawned" end
    if state.reanimationSpawnInProgress == true then return false, "spawn_in_progress" end
    if now < retryAt then return false, "retry_cooldown" end
    state.reanimationSpawnInProgress = true

    -- This is the normal path. The engine transfers the corpse visual,
    -- inventory, worn items, and modData, allocates the server zombie ID,
    -- inserts it into the cell, and removes the corpse.
    if corpse.reanimate then
        zombie = corpse:reanimate()
        usedCorpseReanimation = zombie ~= nil
    end

    -- Keep a narrow fallback for unusual corpses/builds where the engine
    -- method is unavailable or rejects the corpse. This remains authority-only.
    if not usedCorpseReanimation and addZombiesInOutfit then
        x = corpse.getX and corpse:getX() or tonumber(record.x) or 0
        y = corpse.getY and corpse:getY() or tonumber(record.y) or 0
        z = corpse.getZ and corpse:getZ() or tonumber(record.z) or 0
        local appearance = PNC.Identity and PNC.Identity.RollAppearance
            and PNC.Identity.RollAppearance(record) or nil
        outfit = appearance and appearance.outfit or nil
        femaleChance = record.isFemale == true and 100 or 0
        -- This body is ours even though it is created by the same engine call
        -- the population manager uses for husks. Keep it inside the spawn
        -- window so the husk reaper cannot mistake it for a resurrected shell
        -- before PNC stamps its corpse identity.
        if Internal.WithSpawnWindow then
            zombieList = Internal.WithSpawnWindow(function()
                return addZombiesInOutfit(
                    x, y, z, 1, outfit, femaleChance,
                    false, -- crawler
                    false, -- fall on front
                    false, -- fake dead
                    false, -- knocked down
                    false, -- invulnerable
                    false, -- sitting
                    1      -- health
                )
            end)
        else
            zombieList = addZombiesInOutfit(
                x, y, z, 1, outfit, femaleChance,
                false, -- crawler
                false, -- fall on front
                false, -- fake dead
                false, -- knocked down
                false, -- invulnerable
                false, -- sitting
                1      -- health
            )
        end
        zombie = zombieList and zombieList.size
            and zombieList:size() > 0 and zombieList:get(0) or nil
    end
    state.reanimationSpawnInProgress = false
    if not zombie then
        state.reanimationSpawnAttempts =
            (tonumber(state.reanimationSpawnAttempts) or 0) + 1
        state.nextReanimationSpawnAt =
            now + (tonumber(Const.CORPSE_REANIMATE_RETRY_MS) or 2000)
        state.corpseState = "reanimation_retry"
        if record.runtime then
            Internal.mark(
                record,
                "corpse",
                "reanimation_retry",
                "reanimation_spawn_failed",
                tostring(zombieList or "engine_reanimation_failed")
            )
        end
        if state.reanimationSpawnAttempts == 1
            or state.reanimationSpawnAttempts % 10 == 0
        then
            Core.LogWarn("Failed to spawn reanimated NPC zombie npc="
                .. tostring(record.id)
                .. " attempts=" .. tostring(state.reanimationSpawnAttempts))
        end
        return false, "spawn_failed"
    end

    state.reanimationSpawned = true
    state.corpseState = "reanimated"
    if not usedCorpseReanimation then
        if zombie.DoZombieStats then zombie:DoZombieStats() end
        Internal.removeCorpse(corpse)
    end
    local victimSnap = {
        id = tostring(record.id),
        name = tostring(record.name or record.displayName or "Unknown NPC"),
        displayName = tostring(record.displayName or record.name or "Unknown NPC"),
        x = (zombie and zombie.getX and tonumber(zombie:getX())) or tonumber(record.x) or 0,
        y = (zombie and zombie.getY and tonumber(zombie:getY())) or tonumber(record.y) or 0,
        z = (zombie and zombie.getZ and tonumber(zombie:getZ())) or tonumber(record.z) or 0,
        factionID = record.factionID or (record.affiliation and record.affiliation.factionID) or nil,
        affiliation = record.affiliation,
        ownerOnlineID = record.ownerOnlineID,
        ownerUsername = record.ownerUsername,
        abstractGroupId = record.abstractGroupId,
        colonyOwned = record.colonyOwned == true,
        recruited = record.recruited == true,
    }
    if not Lifecycle.ReleaseReanimatedNPC(record, zombie) then
        return false, "release_failed"
    end
    local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
    if beats and type(beats.OnNPCReanimated) == "function" then
        pcall(beats.OnNPCReanimated, victimSnap, zombie, now)
    end
    if PNC.CombatMoraleService
        and type(PNC.CombatMoraleService.OnAllyDowned) == "function"
    then
        PNC.CombatMoraleService.OnAllyDowned(victimSnap, "reanimated", {
            now = now,
            threatCount = 3,
            panic = 0.72,
        })
    end
    return true, zombie
end

return Lifecycle
